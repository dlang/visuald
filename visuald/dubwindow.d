// This file is part of Visual D
//
// Visual D integrates the D programming language into Visual Studio
// Copyright (c) 2025 by Rainer Schuetze, All Rights Reserved
//
// Distributed under the Boost Software License, Version 1.0.
// See accompanying file LICENSE.txt or copy at http://www.boost.org/LICENSE_1_0.txt

module visuald.dubwindow;

import visuald.windows;
import visuald.winctrl;
import visuald.comutil;
import visuald.config;
import visuald.dimagelist;
import visuald.register;
import visuald.hierutil;
import visuald.hierarchy;
import visuald.logutil;
import visuald.fileutil;
import visuald.stringutil;
import visuald.pkgutil;
import visuald.dpackage;
import visuald.wmmsg;

import sdk.win32.commctrl;
import sdk.vsi.vsshell;
import sdk.vsi.vsshell80;

import stdext.array;
import stdext.string;
import stdext.path;

import std.algorithm;
import std.array;
import std.conv;
import std.file;
import std.json;
import std.path;
import std.process : pipeProcess, wait, killProcess = kill, Redirect, ExecConfig = Config, environment;
import std.string;
import std.utf;

private IVsWindowFrame sWindowFrame;
private DubWindowPane  sDubPane;

// The pane window is kept flush with its parent, because that window belongs to the
// shell and is not painted with the current color scheme.  The space around the
// controls is added by the background window, which is ours and is themed.
const int kPaneMargin = 0;
const int kBackMargin = 12;

struct DubProject
{
	string name;      // shown in the combo box
	string file;      // the project file
	string dir;       // directory of the project file
	string manifest;  // dub.json or dub.sdl next to the project
}

struct DubPackage
{
	string name;
	string requested;   // version specification from the manifest
	string resolved;    // version selected by dub
	string description;
	string path;        // directory of the package
	string source;      // where the package comes from, see kSourceProject
	bool   declared;    // listed in the manifest of the project
	bool   active;      // used by the current configuration
}

// What the Source column of the package list tells
enum : string
{
	kSourceProject    = "Project",     // declared in the manifest of the project
	kSourceDependency = "Dependency",  // pulled in by the dependency graph
	kSourceUnused     = "Unused",      // in the graph, but not built
	kSourceOnline     = "Online",      // found in the package registry
}

bool createDubWindow()
{
	if(sWindowFrame)
		return true;

	auto pIVsUIShell = ComPtr!(IVsUIShell)(queryService!(IVsUIShell), false);
	if(!pIVsUIShell)
		return false;

	sDubPane = newCom!DubWindowPane();
	const(wchar)* caption = "Dub Packages"w.ptr;
	HRESULT hr = pIVsUIShell.CreateToolWindow(CTW_fInitNew, 0, sDubPane,
											  &GUID_NULL, &g_dubWinCLSID, &GUID_NULL,
											  null, caption, null, &sWindowFrame);
	if(FAILED(hr))
	{
		// The shell may still hold the tool window registered from an attempt that
		// failed while its pane window was created, and then refuses a new one.
		sWindowFrame = null;
		hr = pIVsUIShell.FindToolWindow(FTW_fForceCreate, &g_dubWinCLSID, &sWindowFrame);
		if(FAILED(hr) || !sWindowFrame)
		{
			returnError(hr);
			sDubPane = null;
			return false;
		}
	}
	return true;
}

bool showDubWindow()
{
	if(!createDubWindow())
		return false;

	if(FAILED(sWindowFrame.Show()))
		return false;

	if(sDubPane)
		sDubPane.projectsChanged();
	return true;
}

bool closeDubWindow()
{
	if(sWindowFrame)
	{
		sWindowFrame.Hide();
		sWindowFrame = release(sWindowFrame);
	}
	return true;
}

/////////////////////////////////////////////////////////////////////////////////
// Running dub

struct DubResult
{
	int    status;
	string output;

	bool ok() { return status == 0; }
}

// The dub executable matching a D compiler, mirroring the resolution done by
// msbuild\dub.targets. The compiler is the name "LDC" or "DMD", or empty to pick
// any installed dub.
string findDubExe(string compiler)
{
	GlobalOptions opt = Package.GetGlobalOptions();

	// an executable configured in Tools > Options takes precedence
	if(opt.dubPath.length && std.file.exists(opt.dubPath))
		return opt.dubPath;

	string ldcdub = normalizeDir(opt.LDC.InstallDir) ~ "bin\\dub.exe";
	string dmddub = normalizeDir(opt.DMD.InstallDir) ~ "windows\\bin\\dub.exe";
	if(compiler == "LDC" && std.file.exists(ldcdub))
		return ldcdub;
	if(compiler == "DMD" && std.file.exists(dmddub))
		return dmddub;
	if(std.file.exists(dmddub))
		return dmddub;
	if(std.file.exists(ldcdub))
		return ldcdub;
	return "dub";
}

// The dub executable matching the compiler the project is built with
string getDubExe(string projfile)
{
	return findDubExe(getProjectDCompiler(projfile));
}

// The DCompiler property of a .vcxproj, used to pick the dub of that compiler
string getProjectDCompiler(string projfile)
{
	try
	{
		string s = cast(string) std.file.read(projfile);
		for(auto t = find(s, "<DCompiler>"); t.length; t = find(t[11 .. $], "<DCompiler>"))
		{
			auto e = find(t[11 .. $], "</DCompiler>");
			if(!e.length)
				continue;
			string v = strip(t[11 .. 11 + e.length]);
			if(v.length)
				return v;
		}
	}
	catch(Exception e)
	{
		logCall(text("reading ", projfile, " failed: ", e.msg));
	}
	return null;
}

// The environment for the dub processes. dub may invoke the compiler or rdmd, e.g. to
// run the pre-generate commands of a package, so the bin directories of the configured
// compilers are added to the PATH.
string[string] dubProcessEnvironment()
{
	string[string] env = environment.toAA();

	GlobalOptions opt = Package.GetGlobalOptions();
	string prefix;
	string ldcbin = opt.LDC.InstallDir.length ? normalizeDir(opt.LDC.InstallDir) ~ "bin" : null;
	string dmdbin = opt.DMD.InstallDir.length ? normalizeDir(opt.DMD.InstallDir) ~ "windows\\bin" : null;
	if(ldcbin !is null && exists(ldcbin))
		prefix ~= ldcbin ~ ";";
	if(dmdbin !is null && exists(dmdbin))
		prefix ~= dmdbin ~ ";";
	if(!prefix.length)
		return env;

	string pathKey = "PATH";
	foreach(key; env.keys)
	{
		if(key.toLower() == "path")
		{
			pathKey = key;
			break;
		}
	}
	string path = env[pathKey];
	env[pathKey] = prefix[0 .. $ - 1] ~ (path.length ? ";" ~ path : null);
	return env;
}

DubResult runDub(string dubexe, string workdir, string[] args)
{
	DubResult res;
	res.status = -1;
	try
	{
		// dub writes its error messages to stderr, so merge it into the output
		auto pipes = pipeProcess([dubexe] ~ args, Redirect.stdin | Redirect.stdout | Redirect.stderrToStdout,
			dubProcessEnvironment(), ExecConfig.suppressConsole, workdir);
		scope(failure) killProcess(pipes.pid);
		pipes.stdin.close(); // dub must not wait for input from the IDE
		string output;
		ubyte[4096] buffer;
		for(ubyte[] chunk = pipes.stdout.rawRead(buffer[]); chunk.length; chunk = pipes.stdout.rawRead(buffer[]))
			output ~= cast(string) chunk;
		res.output = output;
		res.status = wait(pipes.pid);
	}
	catch(Exception e)
	{
		res.output = e.toString();
	}
	return res;
}

// The first non-empty line of the output of a failed dub command
string dubErrorMessage(DubResult res)
{
	foreach (line; splitLines(res.output))
	{
		string s = strip(line);
		if (s.length)
			return s;
	}
	return format("dub failed with exit code %d", res.status);
}

/////////////////////////////////////////////////////////////////////////////////
// Reading the dub manifest and the output of dub describe

JSONValue* jsonMember(JSONValue* v, string name)
{
	if(!v || v.type != JSONType.object)
		return null;
	return name in v.object;
}

string jsonString(JSONValue* v, string name)
{
	if(auto m = jsonMember(v, name))
	{
		if(m.type == JSONType.string)
			return m.str;
		if(m.type == JSONType.integer)
			return to!string(m.integer);
	}
	return null;
}

bool jsonBool(JSONValue* v, string name)
{
	if(auto m = jsonMember(v, name))
		return m.type == JSONType.true_;
	return false;
}

// The dependencies declared in dub.json or dub.sdl
DubPackage[] readManifestDependencies(string manifest)
{
	DubPackage[] pkgs;
	if(!manifest.length || !std.file.exists(manifest))
		return pkgs;

	string text;
	try
		text = cast(string) std.file.read(manifest);
	catch(Exception e)
		return pkgs;

	if(manifest.endsWith(".sdl"))
		pkgs = readSdlDependencies(text);
	else
		pkgs = readJsonDependencies(text);

	// The list keeps the order the entries have in the manifest
	return pkgs;
}

// The dependencies of dub.json in the order they are written in the file.
// std.json collects the members of an object in an associative array, which
// loses that order, so the text of the manifest is scanned instead.
DubPackage[] readJsonDependencies(string text)
{
	DubPackage[] pkgs;
	JsonWalker w = { text };

	while(true)
	{
		ptrdiff_t pos = indexOf(text[w.i .. $], "\"dependencies\"");
		if(pos < 0)
			break;
		w.i += cast(size_t)pos + 14; // length of "\"dependencies\""
		w.skipSpace();
		if(w.i >= text.length || text[w.i] != ':')
			continue;
		w.i++;
		w.skipSpace();
		if(w.i >= text.length)
			break;

		if(text[w.i] == '{')
		{
			w.i++;
			while(true)
			{
				w.skipSpace();
				if(w.i >= text.length || text[w.i] == '}')
					break;
				DubPackage pkg;
				if(!readJsonDependencyEntry(w, pkg))
					break;
				pkgs ~= pkg;
				w.skipSpace();
				if(w.i < text.length && text[w.i] == ',')
					w.i++;
			}
		}
		else if(text[w.i] == '[')
		{
			w.i++;
			while(true)
			{
				w.skipSpace();
				if(w.i >= text.length || text[w.i] != '"')
					break;
				DubPackage pkg;
				pkg.name = w.readString();
				pkg.declared = true;
				if(pkg.name.length)
					pkgs ~= pkg;
				w.skipSpace();
				if(w.i < text.length && text[w.i] == ',')
					w.i++;
			}
		}
		else if(text[w.i] == '"')
		{
			DubPackage pkg;
			pkg.name = w.readString();
			pkg.declared = true;
			if(pkg.name.length)
				pkgs ~= pkg;
		}
		else
			continue; // not a list of dependencies we understand

		break; // only the dependencies of the project itself count
	}
	return pkgs;
}

// Reads one entry of the dependencies object, w is at the quote of the package
// name.  The version specification is either a string or an object with the
// members "version" and "path".
bool readJsonDependencyEntry(ref JsonWalker w, out DubPackage pkg)
{
	if(w.i >= w.text.length || w.text[w.i] != '"')
		return false;
	pkg.name = w.readString();
	if(!pkg.name.length)
		return false;
	pkg.declared = true;

	w.skipSpace();
	if(w.i >= w.text.length || w.text[w.i] != ':')
		return false;
	w.i++;
	w.skipSpace();
	if(w.i >= w.text.length)
		return false;

	if(w.text[w.i] == '"')
		pkg.requested = w.readString();
	else if(w.text[w.i] == '{')
	{
		w.i++;
		while(true)
		{
			w.skipSpace();
			if(w.i >= w.text.length)
				return false;
			if(w.text[w.i] == '}')
			{
				w.i++;
				break;
			}
			if(w.text[w.i] != '"')
				return false;
			string member = w.readString();
			w.skipSpace();
			if(w.i >= w.text.length || w.text[w.i] != ':')
				return false;
			w.i++;
			w.skipSpace();
			if(w.i < w.text.length && w.text[w.i] == '"')
			{
				string value = w.readString();
				if(member == "version")
					pkg.requested = value;
				else if(member == "path")
					pkg.path = value;
			}
			else if(!w.skipValue())
				return false;
			w.skipSpace();
			if(w.i < w.text.length && w.text[w.i] == ',')
				w.i++;
		}
	}
	else if(!w.skipValue())
		return false;
	return true;
}

DubPackage[] readSdlDependencies(string text)
{
	DubPackage[] pkgs;
	foreach(line; splitLines(text))
	{
		string s = strip(line);
		if(!s.length || s.startsWith("//"))
			continue;
		if(!s.startsWith("dependency"))
			continue;

		string rest = strip(s[10 .. $]);
		string name = sdlQuoted(rest);
		if(!name.length)
			continue;

		DubPackage pkg;
		pkg.name = name;
		pkg.declared = true;
		ptrdiff_t vpos = indexOf(rest, "version");
		if(vpos >= 0)
			pkg.requested = sdlQuoted(strip(rest[vpos + 7 .. $]));
		pkgs ~= pkg;
	}
	return pkgs;
}

// The contents of the next double quoted string
string sdlQuoted(string s)
{
	ptrdiff_t q = indexOf(s, "\"");
	if(q < 0)
		return null;
	ptrdiff_t e = indexOf(s[q + 1 .. $], "\"");
	if(e < 0)
		return null;
	return s[q + 1 .. q + 1 + e];
}

// The versions resolved by dub, read from the dub.selections.json lock file
string[string] readSelections(string dir)
{
	string[string] versions;
	if(!dir.length)
		return versions;

	string file = dir ~ "\\dub.selections.json";
	if(!std.file.exists(file))
		return versions;

	try
	{
		auto root = parseJSON(cast(string) std.file.read(file));
		if(root.type != JSONType.object)
			return versions;
		foreach(name, val; root.object)
		{
			if(name == "fileVersion" || name == "versions")
				continue;
			if(val.type == JSONType.string)
				versions[name] = val.str;
		}
		if(auto vers = jsonMember(&root, "versions"))
			if(vers.type == JSONType.object)
				foreach(name, val; vers.object)
					if(val.type == JSONType.string)
						versions[name] = val.str;
	}
	catch(Exception e)
	{
	}
	return versions;
}

// The JSON of the output of a dub command, ignoring any messages dub writes to stderr
string jsonText(string output)
{
	ptrdiff_t first = indexOf(output, "{");
	ptrdiff_t last = lastIndexOf(output, "}");
	if(first < 0 || last < first)
		return null;
	return output[first .. last + 1];
}

// The packages of the resolved dependency graph, from "dub describe"
DubPackage[] readDubDescribe(DubResult res)
{
	DubPackage[] pkgs;
	if(!res.ok())
		return pkgs;

	string text = jsonText(res.output);
	if(!text.length)
		return pkgs;

	JSONValue root;
	try
		root = parseJSON(text);
	catch(Exception e)
		return pkgs;

	auto pk = jsonMember(&root, "packages");
	if(!pk || pk.type != JSONType.array)
		return pkgs;

	foreach(ref p; pk.array)
	{
		if(p.type != JSONType.object)
			continue;
		DubPackage pkg;
		pkg.name = jsonString(&p, "name");
		if(!pkg.name.length)
			continue;
		pkg.resolved = jsonString(&p, "version");
		pkg.description = jsonString(&p, "description");
		pkg.path = jsonString(&p, "path");
		pkg.active = jsonBool(&p, "active");
		pkgs ~= pkg;
	}
	return pkgs;
}

// The packages listed by "dub search"
DubPackage[] readDubSearch(DubResult res)
{
	DubPackage[] pkgs;
	if(!res.ok())
		return pkgs;

	foreach(line; splitLines(res.output))
	{
		string s = strip(line);
		if(!s.length || s.startsWith("="))
			continue;
		ptrdiff_t open = indexOf(s, "(");
		if(open < 0)
			continue;
		ptrdiff_t close = indexOf(s[open + 1 .. $], ")");
		if(close < 0)
			continue;
		close += open + 1;

		DubPackage pkg;
		pkg.name = strip(s[0 .. open]);
		pkg.resolved = s[open + 1 .. close];
		pkg.description = strip(s[close + 1 .. $]);
		pkg.source = kSourceOnline;
		if(pkg.name.length)
			pkgs ~= pkg;
	}
	return pkgs;
}

/////////////////////////////////////////////////////////////////////////////////
// Changing the dub manifest

// Removes a dependency from dub.json without rewriting the whole file, so that the
// formatting and any comments of the manifest are kept.
bool removeJsonDependency(string text, string name, out string result)
{
	result = text;

	JsonWalker w = { text };
	while(true)
	{
		ptrdiff_t pos = indexOf(text[w.i .. $], "\"dependencies\"");
		if(pos < 0)
			return false;
		w.i += cast(int)(pos + 14); // length of "\"dependencies\""
		w.skipSpace();
		if(w.i >= text.length || text[w.i] != ':')
			continue;
		w.i++;
		w.skipSpace();
		if(w.i >= text.length || text[w.i] != '{')
			continue;
		w.i++;

		while(true)
		{
			w.skipSpace();
			if(w.i >= text.length)
				return false;
			if(text[w.i] == '}')
				return false;
			if(text[w.i] != '"')
				return false;

			size_t entryStart = w.i;
			string entry = w.readString();
			w.skipSpace();
			if(w.i >= text.length || text[w.i] != ':')
				return false;
			w.i++;
			if(!w.skipValue())
				return false;

			if(entry == name)
			{
				size_t from = entryStart, to = w.i;
				w.skipSpace();
				if(w.i < text.length && text[w.i] == ',')
					to = ++w.i;
				else
				{
					size_t prev = backSpace(text, entryStart);
					if(prev > 0 && text[prev-1] == ',')
						from = prev - 1;
				}
				result = text[0 .. from] ~ text[to .. $];
				return true;
			}

			w.skipSpace();
			if(w.i < text.length && text[w.i] == ',')
				w.i++;
		}
	}
}

struct JsonWalker
{
	string text;
	size_t i;

	void skipSpace()
	{
		while(i < text.length)
		{
			char c = text[i];
			if(c == ' ' || c == '\t' || c == '\r' || c == '\n')
				i++;
			else if(c == '/' && i+1 < text.length && text[i+1] == '/')
			{
				while(i < text.length && text[i] != '\n')
					i++;
			}
			else if(c == '/' && i+1 < text.length && text[i+1] == '*')
			{
				i += 2;
				while(i+1 < text.length && !(text[i] == '*' && text[i+1] == '/'))
					i++;
				i = i+1 < text.length ? i+2 : text.length;
			}
			else
				break;
		}
	}

	// Reads a quoted string, i is at the opening quote
	string readString()
	{
		size_t start = i;
		skipString();
		string s = text[start .. i];
		return s.length >= 2 ? s[1 .. $-1] : s;
	}

	void skipString()
	{
		if(i < text.length && text[i] == '"')
			i++;
		while(i < text.length)
		{
			char c = text[i];
			if(c == '\\')
			{
				i += 2;
				continue;
			}
			if(c == '"')
			{
				i++;
				return;
			}
			i++;
		}
	}

	// Skips the value at the current position
	bool skipValue()
	{
		skipSpace();
		if(i >= text.length)
			return false;

		char c = text[i];
		if(c == '{' || c == '[')
		{
			int depth = 0;
			while(i < text.length)
			{
				char d = text[i];
				if(d == '"')
				{
					skipString();
					continue;
				}
				if(d == '{' || d == '[')
					depth++;
				else if(d == '}' || d == ']')
				{
					depth--;
					i++;
					if(depth == 0)
						return true;
					continue;
				}
				i++;
			}
			return false;
		}
		if(c == '"')
		{
			skipString();
			return true;
		}

		size_t start = i;
		while(i < text.length && text[i] != ',' && text[i] != '}' && text[i] != ']' &&
			  text[i] != '\r' && text[i] != '\n')
			i++;
		return i > start;
	}
}

size_t backSpace(string s, size_t i)
{
	while(i > 0 && (s[i-1] == ' ' || s[i-1] == '\t' || s[i-1] == '\r' || s[i-1] == '\n'))
		i--;
	return i;
}

// Removes the dependency statement from dub.sdl
bool removeSdlDependency(string text, string name, out string result)
{
	bool removed = false;
	bool inBlock = false;
	string[] lines;

	foreach(line; splitLines(text))
	{
		string s = strip(line);
		if(inBlock)
		{
			if(s.endsWith("}"))
				inBlock = false;
			continue;
		}
		if(s.startsWith("dependency") && sdlQuoted(strip(s[10 .. $])) == name)
		{
			removed = true;
			inBlock = s.endsWith("{");
			continue;
		}
		lines ~= line;
	}

	result = join(lines, "\n");
	return removed;
}

// Adds a dependency to dub.json without rewriting the whole file, so that the
// order of the entries and the formatting of the manifest are kept.
bool addJsonDependency(string text, string name, string ver, out string result)
{
	result = text;
	JsonWalker w = { text };

	while(true)
	{
		ptrdiff_t pos = indexOf(text[w.i .. $], "\"dependencies\"");
		if(pos < 0)
			break;
		size_t keyStart = w.i + cast(size_t)pos;
		w.i = keyStart + 14; // length of "\"dependencies\""
		w.skipSpace();
		if(w.i >= text.length || text[w.i] != ':')
			continue;
		w.i++;
		w.skipSpace();
		if(w.i >= text.length || text[w.i] != '{')
			return false; // dub has to rewrite a manifest we cannot walk

		size_t open = w.i;
		w.i++;
		size_t after = w.i;   // the place a further entry can be appended to
		bool comma = false;
		while(true)
		{
			w.skipSpace();
			if(w.i >= text.length)
				return false;
			if(text[w.i] == '}')
				break;
			if(text[w.i] != '"')
				return false;
			if(w.readString() == name)
				return false;   // the package is a dependency already
			w.skipSpace();
			if(w.i >= text.length || text[w.i] != ':')
				return false;
			w.i++;
			if(!w.skipValue())
				return false;
			after = w.i;
			comma = false;
			w.skipSpace();
			if(w.i < text.length && text[w.i] == ',')
			{
				w.i++;
				after = w.i;
				comma = true;
			}
		}

		string entry = "\"" ~ name ~ "\": \"" ~ ver ~ "\"";
		if(after == open+1 || indexOf(text[open+1 .. after], '\n') < 0)
			result = text[0 .. after] ~ (after == open+1 ? " " : ", ") ~ entry ~ text[after .. $];
		else
			result = text[0 .. after] ~ (comma ? "" : ",") ~ "\n" ~
				memberIndent(text, open, keyStart) ~ entry ~ text[after .. $];
		return true;
	}

	// The manifest has no dependencies yet, so add the object holding them
	ptrdiff_t start = indexOf(text, "{");
	if(start < 0)
		return false;
	size_t open = cast(size_t)start;
	size_t close = matchBrace(text, open);
	if(close == size_t.max)
		return false;

	size_t prev = backSpace(text, close);   // behind the last member of the object
	if(prev <= open+1)  // an empty manifest
	{
		result = text[0 .. close] ~ "\"dependencies\": { \"" ~ name ~ "\": \"" ~ ver ~ "\" }" ~ text[close .. $];
		return true;
	}

	string keyIndent = lineIndent(text, prev - 1);  // where a further member of the object goes
	string block = "\"dependencies\": {\n" ~ keyIndent ~ (indexOf(keyIndent, '\t') >= 0 ? "\t" : "  ") ~
		"\"" ~ name ~ "\": \"" ~ ver ~ "\"\n" ~ keyIndent ~ "}";
	result = text[0 .. prev] ~ (text[prev-1] == ',' ? "\n" : ",\n") ~ keyIndent ~ block ~ text[prev .. $];
	return true;
}

// Adds a dependency statement to dub.sdl, behind the statements that are there
bool addSdlDependency(string text, string name, string ver, out string result)
{
	result = text;
	string eol = indexOf(text, "\r\n") >= 0 ? "\r\n" : "\n";

	size_t i, insertAt, after;
	string indent;
	bool found;
	while(i <= text.length)
	{
		size_t e = i;
		while(e < text.length && text[e] != '\r' && text[e] != '\n')
			e++;
		string line = text[i .. e];
		string s = strip(line);
		if(s.startsWith("dependency"))
		{
			if(sdlQuoted(strip(s[10 .. $])) == name)
				return false;   // the package is a dependency already
			found = true;
			insertAt = e;
			after = 0;
			while(after < line.length && (line[after] == ' ' || line[after] == '\t'))
				after++;
			indent = line[0 .. after];
		}
		if(e >= text.length)
			break;
		i = e + (text[e] == '\r' && e+1 < text.length && text[e+1] == '\n' ? 2 : 1);
	}

	string stmt = "dependency \"" ~ name ~ "\" version=\"" ~ ver ~ "\"";
	if(found)
		result = text[0 .. insertAt] ~ eol ~ indent ~ stmt ~ text[insertAt .. $];
	else
		result = (text.length && !text.endsWith("\n") ? text ~ eol : text) ~ stmt ~ eol;
	return true;
}

// The white space that indents the members of the object at open.  An object
// written on a single line is indented like its key, plus a tab.
string memberIndent(string text, size_t open, size_t keyStart)
{
	ptrdiff_t nl = indexOf(text[open + 1 .. $], "\n");
	if(nl >= 0)
	{
		size_t i = open + 1 + cast(size_t)nl + 1;
		size_t start = i;
		while(i < text.length && (text[i] == ' ' || text[i] == '\t'))
			i++;
		if(i > start)
			return text[start .. i];
	}
	size_t start = keyStart;
	while(start > 0 && (text[start-1] == ' ' || text[start-1] == '\t'))
		start--;
	return text[start .. keyStart] ~ "\t";
}

// The white space at the start of the line that holds position i
string lineIndent(string text, size_t i)
{
	size_t s = i;
	while(s > 0 && text[s-1] != '\n' && text[s-1] != '\r')
		s--;
	size_t e = s;
	while(e < text.length && (text[e] == ' ' || text[e] == '\t'))
		e++;
	return text[s .. e];
}

// The closing brace of the object that starts at open
size_t matchBrace(string text, size_t open)
{
	JsonWalker w = { text, open };
	int depth = 0;
	while(w.i < text.length)
	{
		char c = text[w.i];
		if(c == '"')
		{
			w.skipString();
			continue;
		}
		if(c == '{' || c == '[')
			depth++;
		else if(c == '}' || c == ']')
		{
			depth--;
			if(depth == 0)
				return w.i;
		}
		w.i++;
	}
	return size_t.max;
}

/////////////////////////////////////////////////////////////////////////////////
// The tool window

class DubWindowBack : Dialog
{
	this(Window parent, DubWindowPane pane)
	{
		mPane = pane;
		super(parent);
	}

	override LRESULT WindowProc(HWND hWnd, uint uMsg, WPARAM wParam, LPARAM lParam)
	{
		BOOL fHandled;
		LRESULT rc = mPane._WindowProc(hWnd, uMsg, wParam, lParam, fHandled);
		if(fHandled)
			return rc;
		return super.WindowProc(hWnd, uMsg, wParam, lParam);
	}

	DubWindowPane mPane;
}

class DubWindowPane : DisposingComObject, IVsWindowPane
{
	IServiceProvider mSite;

	DubProject[] _projects;
	DubPackage[] _packages;
	string _manifest;
	string _dubExe;
	bool _showAll = false;
	bool _loading = false;
	string _searchTerm;   // the term the packages in the list are filtered by

	Window _wndParent;
	DubWindowBack _wndBack;
	HFONT mDlgFont;
	int fWidth, fHeight;
	int mTextHeight, mTextWidth;

	// The size the shell announced for the pane, used until it has sized its window
	int paneWidth, paneHeight;

	Label _wndProjectLabel;
	ComboBox _wndProject;
	Label _wndPackageLabel;
	Text _wndPackage;
	Button _wndAdd;
	Button _wndRemove;
	Label _wndSearchLabel;
	Text _wndSearch;
	Button _wndSearchButton;
	Button _wndUpgrade;
	Button _wndRefresh;
	ListView _wndList;
	CheckBox _wndShowAll;
	Label _wndStatus;

	override HRESULT QueryInterface(const IID* riid, void** pvObject)
	{
		if (queryInterface!(IVsWindowPane)(this, riid, pvObject))
			return S_OK;
		if (*riid == IVsCodeWindow.iid || *riid == IServiceProvider.iid || *riid == IVsTextView.iid)
			return E_NOINTERFACE;
		return super.QueryInterface(riid, pvObject);
	}

	override void Dispose()
	{
		mSite = release(mSite);
	}

	HRESULT SetSite(IServiceProvider psp)
	{
		mSite = release(mSite);
		mSite = addref(psp);
		return S_OK;
	}

	HRESULT CreatePaneWindow(const HWND hwndParent, const int x, const int y, const int cx, const int cy, HWND* hwnd)
	{
		if (!hwnd)
			return E_POINTER;

		// Create the parent window, and the back window that is used to paint the
		// background of the pane.
		_wndParent = new Window(hwndParent);
		_wndParent.watchSize(&_OnParentResize);
		_wndBack = new DubWindowBack(_wndParent, this);

		// The shell often has not sized its window yet when it creates the pane, so
		// lay the controls out at the size it has announced for them.
		paneWidth = cx;
		paneHeight = cy;
		_CheckSize();

		// Initialize the controls of the pane.
		BOOL fHandled;
		_WindowProc(_wndBack.hwnd, WM_INITDIALOG, 0, 0, fHandled);

		// Position the back window, and show it.
		_CheckSize();
		_wndBack.applyTheme();
		_wndBack.setVisible(true);

		*hwnd = _wndParent.hwnd;
		return S_OK;
	}

	HRESULT GetDefaultSize(SIZE* pSize)
	{
		if (!pSize)
			return E_POINTER;
		pSize.cx = scaleSystemPixels(600);
		pSize.cy = scaleSystemPixels(400);
		return S_OK;
	}

	HRESULT ClosePane()
	{
		if (_wndParent !is null)
		{
			_wndParent.Dispose();
			_wndParent = null;
			_wndBack = null;
		}
		_wndProjectLabel = null;
		_wndProject = null;
		_wndPackageLabel = null;
		_wndPackage = null;
		_wndAdd = null;
		_wndRemove = null;
		_wndSearchLabel = null;
		_wndSearch = null;
		_wndSearchButton = null;
		_wndUpgrade = null;
		_wndRefresh = null;
		_wndList = null;
		_wndShowAll = null;
		_wndStatus = null;
		mDlgFont = deleteDialogFont(mDlgFont);
		_projects = null;
		_packages = null;
		return S_OK;
	}

	HRESULT LoadViewState(IStream /*pStream*/)
	{
		returnError(E_NOTIMPL);
		return E_NOTIMPL;
	}

	HRESULT SaveViewState(IStream /*pStream*/)
	{
		returnError(E_NOTIMPL);
		return E_NOTIMPL;
	}

	HRESULT TranslateAccelerator(MSG* /*pMsg*/)
	{
		returnError(E_NOTIMPL);
		return E_NOTIMPL;
	}

	LRESULT _WindowProc(HWND hWnd, uint uMsg, WPARAM wParam, LPARAM lParam, out BOOL fHandled)
	{
		return _HandleMessage(hWnd, uMsg, wParam, lParam, fHandled);
	}

	LRESULT _HandleMessage(HWND hWnd, uint uMsg, WPARAM wParam, LPARAM lParam, out BOOL fHandled)
	{
		LRESULT rc = 0;
		fHandled = TRUE;
		switch (uMsg)
		{
		case WM_CREATE:
		case WM_INITDIALOG:
			rc = _OnInitDialog(hWnd, wParam, lParam);
			break;

		case WM_DESTROY:
			_onDestroy();
			break;

		case WM_SIZE:
			if (hWnd == _wndBack.hwnd)
			{
				int w = LOWORD(lParam);
				int h = HIWORD(lParam);
				_layoutViews(w, h);
			}
			break;

		case WM_KEYDOWN:
		case WM_SYSKEYDOWN:
			switch (wParam)
			{
			case VK_ESCAPE:
				if (sWindowFrame)
					sWindowFrame.Hide();
				break;
			default:
				fHandled = FALSE;
				break;
			}
			break;

		case WM_NCACTIVATE:
		case WM_SETFOCUS:
			_OnSetFocus();
			fHandled = FALSE;
			break;

		case WM_COMMAND:
			ushort id = ushort(LOWORD(wParam));
			ushort code = ushort(HIWORD(wParam));
			switch (id)
			{
			case IDC_DUB_PROJECT:
				if (code == CBN_SELCHANGE)
					_onSelectProject();
				break;
			case IDC_DUB_PACKAGE:
				if (code == 0)
					_onAdd();
				break;
			case IDC_DUB_SEARCH:
				if (code == 0)
					_onSearch();
				else if (code == EN_CHANGE)
					_onFilter();
				break;
			case IDC_DUB_ADD:
				_onAdd();
				break;
			case IDC_DUB_REMOVE:
				_onRemove();
				break;
			case IDC_DUB_SEARCH_BUTTON:
				_onSearch();
				break;
			case IDC_DUB_UPGRADE:
				_onUpgrade();
				break;
			case IDC_DUB_REFRESH:
				_onRefresh();
				break;
			case IDC_DUB_SHOWALL:
				if (code == BN_CLICKED)
				{
					_showAll = _wndShowAll.isChecked();
					showPackages();
				}
				break;
			default:
				fHandled = FALSE;
				break;
			}
			break;

		case WM_NOTIFY:
			NMHDR* nmhdr = cast(NMHDR*)lParam;
			switch (nmhdr.idFrom)
			{
			case IDC_DUB_LIST:
				switch (nmhdr.code)
				{
				case NM_DBLCLK:
					_onOpenManifest();
					break;
				case LVN_ITEMCHANGED:
					_onSelectPackage();
					break;
				default:
					fHandled = FALSE;
					break;
				}
				break;
			default:
				fHandled = FALSE;
				break;
			}
			break;

		default:
			fHandled = FALSE;
			break;
		}
		return rc;
	}

	// Called for each size change of the parent window, through a subclass procedure.
	// Resizing the pane window here lays out the controls while the tool window is
	// dragged, instead of only when the shell gets round to polling the pane.
	extern(D) void _OnParentResize()
	{
		_CheckSize();
	}

	void _CheckSize()
	{
		if (!_wndParent || !_wndBack)
			return;
		RECT rc;
		_wndParent.GetClientRect(&rc);
		int w = rc.right - rc.left;
		int h = rc.bottom - rc.top;
		if (w <= 0 || h <= 0) // the shell has not sized its window, or hid it
		{
			w = paneWidth;
			h = paneHeight;
		}
		if (w <= 0 || h <= 0)
			return;
		paneWidth = w;
		paneHeight = h;

		_wndBack.GetClientRect(&rc);
		if (rc.right - rc.left == w - 2*kPaneMargin && rc.bottom - rc.top == h - 2*kPaneMargin)
			return;
		_wndBack.SetWindowPos(null, kPaneMargin, kPaneMargin, w - 2*kPaneMargin, h - 2*kPaneMargin,
			SWP_NOZORDER | SWP_NOACTIVATE);
	}

	LRESULT _OnInitDialog(HWND hDlg, WPARAM wParam, LPARAM lParam)
	{
		updateEnvironmentFont();
		if (!mDlgFont)
			mDlgFont = newDialogFont();
		GetFontMetrics(mDlgFont, fWidth, fHeight);
		mTextHeight = fHeight + 4;
		mTextWidth = fWidth;

		_wndProjectLabel = new Label(_wndBack, "Project:", 0);
		_wndProject = new ComboBox(_wndBack, null, false, IDC_DUB_PROJECT);

		_wndPackageLabel = new Label(_wndBack, "Package:", 0);
		_wndPackage = new Text(_wndBack, "", IDC_DUB_PACKAGE);
		_wndAdd = new Button(_wndBack, "Add", IDC_DUB_ADD);
		_wndRemove = new Button(_wndBack, "Remove", IDC_DUB_REMOVE);

		_wndSearchLabel = new Label(_wndBack, "Search:", 0);
		_wndSearch = new Text(_wndBack, "", IDC_DUB_SEARCH);
		_wndSearchButton = new Button(_wndBack, "Search", IDC_DUB_SEARCH_BUTTON);
		_wndUpgrade = new Button(_wndBack, "Upgrade", IDC_DUB_UPGRADE);
		_wndRefresh = new Button(_wndBack, "Refresh", IDC_DUB_REFRESH);

		_wndList = new ListView(_wndBack,
			LVS_REPORT | LVS_SINGLESEL | LVS_SHOWSELALWAYS | LVS_ALIGNLEFT | LVS_SHAREIMAGELISTS |
			WS_BORDER | WS_TABSTOP, 0, IDC_DUB_LIST);
			_wndList.SendMessage(LVM_SETEXTENDEDLISTVIEWSTYLE,
			LVS_EX_FULLROWSELECT | LVS_EX_DOUBLEBUFFER | LVS_EX_LABELTIP,
			LVS_EX_FULLROWSELECT | LVS_EX_DOUBLEBUFFER | LVS_EX_LABELTIP);
		foreach (i, col; ["Package", "Source", "Requested", "Resolved", "Description"])
		{
			LVCOLUMNW colw;
			colw.mask = LVCF_FMT | LVCF_TEXT | LVCF_WIDTH;
			colw.fmt = LVCFMT_LEFT;
			colw.cx = 100;
			colw.pszText = cast(wchar*)toUTF16z(col);
			SendMessageW(_wndList.hwnd, LVM_INSERTCOLUMNW, i, cast(LPARAM)&colw);
		}

		_wndShowAll = new CheckBox(_wndBack, "Show unused packages", IDC_DUB_SHOWALL);
		_wndStatus = new Label(_wndBack, "", 0);

		_createTips();

		_wndBack.applyTheme();

		RECT r;
		_wndBack.GetClientRect(&r);
		_layoutViews(r.right - r.left, r.bottom - r.top);

		refreshProjects();
		return 1;
	}

	// The hints shown while the mouse rests on one of the controls
	void _createTips()
	{
		_wndProject.setTip("The project whose dub packages are listed below.");
		_wndPackage.setTip("The name of the package to add to the dependencies of the project.");
		_wndAdd.setTip("Adds the package named in the field to the dependencies of the project, keeping the order and the formatting of the manifest.");
		_wndRemove.setTip("Removes the selected package from the manifest of the project.\nOnly packages declared by the project can be removed.");
		_wndSearch.setTip("Filters the list below by name and description.\nPress Enter to query the package registry, which matches descriptions too.");
		_wndSearchButton.setTip("dub search: looks in the package registry for packages whose name or description matches the term.");
		_wndUpgrade.setTip("dub upgrade: selects the latest versions matching the manifest and writes them to dub.selections.json.");
		_wndRefresh.setTip("Reads the manifest again and resolves the dependency graph.");
		_wndShowAll.setTip("Also lists the packages of the dependency graph that the current configuration does not build.");
	}

	void _layoutViews(int w, int h)
	{
		if (!_wndProject)
			return;

		HWND hwnd = _wndBack.hwnd;
		int m = scalePixels(hwnd, kBackMargin);
		int gap = scalePixels(hwnd, 6);
		int lh = mTextHeight;
		int btnw = mTextWidth * 10;
		int btnh = mTextHeight + scalePixels(hwnd, 6);
		int edh = mTextHeight + scalePixels(hwnd, 4);
		int labelw = mTextWidth * 8;
		int x = m;
		int right = w - m;
		int y = m;

		_wndProjectLabel.setRect(x, y + (btnh - lh) / 2, labelw, lh);
		_wndProject.setRect(x + labelw + gap, y, fieldWidth(right - (x + labelw + gap)), edh);
		y += btnh + gap;

		_wndPackageLabel.setRect(x, y + (btnh - lh) / 2, labelw, lh);
		int addx = right - btnw;
		int remx = addx - btnw - gap;
		_wndPackage.setRect(x + labelw + gap, y, fieldWidth(remx - gap - (x + labelw + gap)), edh);
		_wndAdd.setRect(addx, y, btnw, btnh);
		_wndRemove.setRect(remx, y, btnw, btnh);
		y += btnh + gap;

		_wndSearchLabel.setRect(x, y + (btnh - lh) / 2, labelw, lh);
		int refreshx = right - btnw;
		int upgx = refreshx - btnw - gap;
		int searx = upgx - btnw - gap;
		_wndSearch.setRect(x + labelw + gap, y, fieldWidth(searx - gap - (x + labelw + gap)), edh);
		_wndSearchButton.setRect(searx, y, btnw, btnh);
		_wndUpgrade.setRect(upgx, y, btnw, btnh);
		_wndRefresh.setRect(refreshx, y, btnw, btnh);
		y += btnh + gap;

		int bottomy = h - m - btnh;
		_wndShowAll.setRect(x, bottomy, mTextWidth * 22, btnh);
		int statusx = x + mTextWidth * 22 + gap;
		_wndStatus.setRect(statusx, bottomy + (btnh - lh) / 2, fieldWidth(right - statusx), lh);

		// A short window just leaves no room for the list, but the controls that are
		// there still follow the size of the pane.
		int listy = y;
		int listh = bottomy - gap - listy;
		int listw = fieldWidth(right - x);
		_wndList.setRect(x, listy, listw, fieldWidth(listh));

		// The columns follow the width of the window
		_setColumnWidth(0, listw * 24 / 100);
		_setColumnWidth(1, listw * 12 / 100);
		_setColumnWidth(2, listw * 12 / 100);
		_setColumnWidth(3, listw * 12 / 100);
		_setColumnWidth(4, listw - listw * 60 / 100);
	}

	// A distance that shrinks to nothing in a small window instead of turning negative
	static int fieldWidth(int w)
	{
		return w > 0 ? w : 0;
	}

	void _setColumnWidth(int col, int w)
	{
		if (!_wndList)
			return;
		LVCOLUMNW colw;
		colw.mask = LVCF_WIDTH;
		colw.cx = w;
		SendMessageW(_wndList.hwnd, LVM_SETCOLUMNW, col, cast(LPARAM)&colw);
	}

	void _OnSetFocus()
	{
		// The IDE does not announce a change of the color scheme, so pick up the
		// current colors when the window becomes active
		Package.GetGlobalOptions().applyToolWindowTheme();
	}

	void _onDestroy()
	{
		_wndProjectLabel = null;
		_wndProject = null;
		_wndPackageLabel = null;
		_wndPackage = null;
		_wndAdd = null;
		_wndRemove = null;
		_wndSearchLabel = null;
		_wndSearch = null;
		_wndSearchButton = null;
		_wndUpgrade = null;
		_wndRefresh = null;
		_wndList = null;
		_wndShowAll = null;
		_wndStatus = null;
	}

	void setStatus(string text)
	{
		if (_wndStatus)
		{
			_wndStatus.setText(text);
			if (HWND hwnd = _wndBack ? _wndBack.hwnd : null)
				UpdateWindow(hwnd);
		}
	}

	/////////////////////////////////////////////////////////////////////////////////
	// The projects of the solution and the packages of the selected one

	// Called when the window is shown, to pick up projects added while it was hidden
	void projectsChanged()
	{
		if (!_wndProject)
			return;
		_CheckSize();
		refreshProjects();
		loadPackages();
	}

	bool refreshProjects()
	{
		if (!_wndProject)
			return false;

		DubProject[] projects = enumDubProjects();

		bool changed = projects.length != _projects.length;
		if (!changed)
			foreach (i, p; projects)
				if (p.file != _projects[i].file)
				{
					changed = true;
					break;
				}

		if (changed)
		{
			string selFile = selectedProjectFile();
			_projects = projects;

			_wndProject.SendMessage(CB_RESETCONTENT);
			foreach (p; _projects)
				SendMessageW(_wndProject.hwnd, CB_ADDSTRING, 0, cast(LPARAM)_toUTF16z(p.name));

			int sel = 0;
			foreach (i, p; _projects)
				if (p.file == selFile)
				{
					sel = cast(int)i;
					break;
				}
			_wndProject.setSelection(sel);
		}
		return changed;
	}

	string selectedProjectFile()
	{
		int i = _wndProject ? _wndProject.getSelection() : -1;
		if (i < 0 || i >= _projects.length)
			return null;
		return _projects[i].file;
	}

	DubProject selectedProject()
	{
		DubProject prj;
		int i = _wndProject ? _wndProject.getSelection() : -1;
		if (i >= 0 && i < _projects.length)
			prj = _projects[i];
		return prj;
	}

	void _onSelectProject()
	{
		// The hits of a search belong to the project they were found for
		_searchTerm = null;
		_searchHits = null;
		if (_wndSearch)
			_wndSearch.setText("");
		loadPackages();
	}

	void loadPackages()
	{
		if (!_wndList)
			return;

		// The hits of a search are kept, so that adding one of them keeps the
		// results of the search on the screen.
		_packages = null;

		DubProject prj = selectedProject();
		if (!prj.file.length)
		{
			_manifest = null;
			_dubExe = null;
			setStatus("The solution contains no project.");
			showPackages();
			return;
		}

		_manifest = prj.manifest;
		_dubExe = getDubExe(prj.file);
		if (!_manifest.length)
		{
			setStatus("The project directory contains no dub.json or dub.sdl.");
			showPackages();
			return;
		}

		string dir = dirName(_manifest);
		DubPackage[] deps = readManifestDependencies(_manifest);
		string[string] selections = readSelections(dir);
		foreach (ref dep; deps)
		{
			dep.source = kSourceProject;
			if (auto v = dep.name in selections)
				dep.resolved = *v;
		}

		setStatus("Resolving packages ...");
		DubResult res = runDub(_dubExe, dir, ["describe", "--quiet"]);
		if (!res.ok())
			setStatus("dub describe failed: " ~ dubErrorMessage(res));
		else
		{
			DubPackage[] all = readDubDescribe(res);

			foreach (ref dep; deps)
				foreach (ref pkg; all)
					if (dep.name == pkg.name)
					{
						if (!dep.resolved.length)
							dep.resolved = pkg.resolved;
						dep.description = pkg.description;
						if (!dep.path.length)
							dep.path = pkg.path;
						dep.active = pkg.active;
						break;
					}

			foreach (pkg; all)
			{
				bool declared = false;
				foreach (dep; deps)
					if (dep.name == pkg.name)
					{
						declared = true;
						break;
					}
				if (!declared)
				{
					pkg.declared = false;
					pkg.source = pkg.active ? kSourceDependency : kSourceUnused;
					_packages ~= pkg;
				}
			}

			if (!deps.length)
				setStatus("The manifest of the project has no dependencies.");
			else
				setStatus(format("%d packages of the project, %d in its dependency graph.", deps.length, all.length));
		}

		_packages = deps ~ _packages;
		showPackages();
	}

	// The rows currently shown in the list
	DubPackage[] _rows;
	DubPackage[] _searchHits;

	// The search term is matched against the name and the description
	bool matchesSearch(ref DubPackage pkg)
	{
		if (!_searchTerm.length)
			return true;
		string term = toLower(_searchTerm);
		return indexOf(toLower(pkg.name), term) >= 0
			|| indexOf(toLower(pkg.description), term) >= 0;
	}

	void showPackages()
	{
		if (!_wndList)
			return;

		_wndList.SendMessage(LVM_DELETEALLITEMS);

		// The packages of the project stay on the screen while searching online,
		// the Source column tells the two groups apart.
		DubPackage[] rows;
		foreach (ref pkg; _packages)
			if ((_showAll || pkg.declared || pkg.active) && matchesSearch(pkg))
				rows ~= pkg;

		foreach (ref pkg; _searchHits)
			if (!hasName(rows, pkg.name))
				rows ~= pkg;

		foreach (i, ref pkg; rows)
		{
			LVITEM lvi;
			lvi.mask = LVIF_TEXT;
			lvi.iItem = cast(int)i;
			lvi.iSubItem = 0;
			lvi.pszText = _toUTF16z(pkg.name);
			_wndList.SendItemMessage(LVM_INSERTITEM, lvi);

			_setSubItem(i, 1, pkg.source);
			_setSubItem(i, 2, pkg.requested);
			_setSubItem(i, 3, pkg.resolved);
			_setSubItem(i, 4, pkg.description);
		}
		_rows = rows;

		if (_wndRemove)
			_wndRemove.setEnabled(false);
	}

	// A package the project uses needs no second row for the version found online
	static bool hasName(ref DubPackage[] rows, string name)
	{
		foreach (ref pkg; rows)
			if (pkg.name == name)
				return true;
		return false;
	}

	// How many of the rows shown are packages of the project (or found online)
	int countRows(bool online)
	{
		int n = 0;
		foreach (ref pkg; _rows)
			if ((pkg.source == kSourceOnline) == online)
				n++;
		return n;
	}

	void _setSubItem(size_t item, int sub, string text)
	{
		LVITEM lvi;
		lvi.mask = LVIF_TEXT;
		lvi.iItem = cast(int)item;
		lvi.iSubItem = sub;
		lvi.pszText = _toUTF16z(text);
		_wndList.SendItemMessage(LVM_SETITEM, lvi);
	}

	DubPackage selectedPackage()
	{
		DubPackage pkg;
		if (!_wndList || !_rows.length)
			return pkg;
		int i = cast(int)_wndList.SendMessage(LVM_GETNEXTITEM, -1, LVNI_SELECTED);
		if (i < 0 || i >= _rows.length)
			return pkg;
		return _rows[i];
	}

	void _onSelectPackage()
	{
		DubPackage pkg = selectedPackage();
		if (_wndRemove)
			_wndRemove.setEnabled(pkg.declared);
		if (pkg.name.length)
		{
			// The list has no tool tip of its own, because its columns already
			// show a tip for text that is too wide to fit.
			string ver = pkg.resolved.length ? " " ~ pkg.resolved : "";
			setStatus(pkg.source == kSourceOnline
				? format("%s%s is offered by the package registry. Double-click puts its name in the Package field.", pkg.name, ver)
				: format("%s%s (%s). Double-click opens its manifest.", pkg.name, ver, pkg.source));
		}
	}

	/////////////////////////////////////////////////////////////////////////////////
	// The commands of the window

	void _onRefresh()
	{
		_searchTerm = null;
		_searchHits = null;
		if (_wndSearch)
			_wndSearch.setText("");
		refreshProjects();
		loadPackages();
	}

	void _onAdd()
	{
		if (!_manifest.length)
		{
			setStatus("The project has no dub.json or dub.sdl to add a package to.");
			return;
		}

		string name = strip(_wndPackage.getText());
		if (!name.length)
			name = strip(selectedPackage().name);
		if (!name.length)
		{
			setStatus("Enter the name of the package to add, or select one from the list.");
			return;
		}
		if (isDeclared(name))
		{
			setStatus(format("%s is already a dependency of the project.", name));
			return;
		}

		setStatus(format("Looking up %s ...", name));
		string error;
		string ver = registryVersion(name, error);
		if (error.length)
		{
			setStatus(format("Searching for %s failed: %s", name, error));
			return;
		}
		if (!ver.length)
		{
			setStatus(format("The package registry has no package named %s.", name));
			return;
		}

		// "dub add" rewrites the whole manifest, which does not keep the order of
		// its entries, so the new entry is written into the file by hand.
		string text, result;
		try
			text = cast(string) std.file.read(_manifest);
		catch (Exception e)
		{
			setStatus("Reading " ~ baseName(_manifest) ~ " failed: " ~ e.msg);
			return;
		}

		bool added = _manifest.endsWith(".sdl") ? addSdlDependency(text, name, ver, result)
													: addJsonDependency(text, name, ver, result);
		if (added)
		{
			try
				std.file.write(_manifest, result);
			catch (Exception e)
			{
				setStatus("Writing " ~ baseName(_manifest) ~ " failed: " ~ e.msg);
				return;
			}
		}
		else // a manifest that cannot be edited by hand is left to dub
		{
			setStatus(format("Adding %s ...", name));
			DubResult res = runDub(_dubExe, dirName(_manifest), ["add", name]);
			if (!res.ok())
			{
				setStatus(format("dub add %s failed: %s", name, dubErrorMessage(res)));
				return;
			}
		}

		_wndPackage.setText("");
		setStatus(format("Added %s %s to %s.", name, ver, baseName(_manifest)));
		loadPackages(); // dub describe resolves the new dependency
	}

	// Whether the manifest already names this package
	bool isDeclared(string name)
	{
		foreach (ref pkg; _packages)
			if (pkg.declared && pkg.name == name)
				return true;
		return false;
	}

	// The version "dub add" would write for a package of the registry
	string registryVersion(string name, out string error)
	{
		DubResult res = runDub(_dubExe, null, ["search", name]);
		if (!res.ok())
		{
			error = dubErrorMessage(res);
			return null;
		}
		foreach (ref pkg; readDubSearch(res))
			if (pkg.name == name)
				return pkg.resolved.length ? "~>" ~ pkg.resolved : "*";
		return null;
	}

	void _onRemove()
	{
		if (!_manifest.length)
		{
			setStatus("The project has no dub.json or dub.sdl to remove a package from.");
			return;
		}

		DubPackage pkg = selectedPackage();
		if (!pkg.name.length)
		{
			setStatus("Select a package to remove.");
			return;
		}
		if (!pkg.declared)
		{
			setStatus(format("%s is not a dependency of the project.", pkg.name));
			return;
		}
		if (UtilMessageBox(format("Remove %s from %s?", pkg.name, baseName(_manifest)),
			MB_YESNO | MB_ICONQUESTION, "Remove Dub Package") != IDYES)
			return;

		string text, result;
		try
			text = cast(string) std.file.read(_manifest);
		catch (Exception e)
		{
			setStatus("Reading " ~ baseName(_manifest) ~ " failed: " ~ e.msg);
			return;
		}

		bool removed = _manifest.endsWith(".sdl") ? removeSdlDependency(text, pkg.name, result)
													: removeJsonDependency(text, pkg.name, result);
		if (!removed)
		{
			setStatus(format("Failed to find %s in %s.", pkg.name, baseName(_manifest)));
			return;
		}

		try
			std.file.write(_manifest, result);
		catch (Exception e)
		{
			setStatus("Writing " ~ baseName(_manifest) ~ " failed: " ~ e.msg);
			return;
		}

		setStatus(format("Removed %s from %s.", pkg.name, baseName(_manifest)));
		loadPackages();
	}

	void _onSearch()
	{
		string term = strip(_wndSearch.getText());
		_searchTerm = term;
		if (!term.length)
		{
			_searchHits = null;
			showPackages();
			setStatus("The search field filters the list below by name and description. "
				~ "Press Search to query the package registry for the term.");
			return;
		}

		setStatus(format("Searching for %s ...", term));
		DubResult res = runDub(_dubExe, null, ["search", term]);
		if (!res.ok())
		{
			_searchHits = null;
			setStatus(format("dub search %s failed: %s", term, dubErrorMessage(res)));
		}
		else
			_searchHits = readDubSearch(res);
		showPackages();
		if (_searchHits.length)
			setStatus(format("%d packages of the project match %s, %d found online.",
				countRows(false), term, countRows(true)));
	}

	// Typing in the search field filters the packages of the project by name and
	// description, without waiting for the registry to be queried
	void _onFilter()
	{
		_searchTerm = strip(_wndSearch.getText());
		showPackages();
		if (_searchTerm.length)
			setStatus(format("%d packages of the project match %s.", countRows(false), _searchTerm));
	}

	void _onUpgrade()
	{
		if (!_manifest.length)
		{
			setStatus("The project has no dub.json or dub.sdl to upgrade.");
			return;
		}

		setStatus("Upgrading dependencies ...");
		DubResult res = runDub(_dubExe, dirName(_manifest), ["upgrade"]);
		if (!res.ok())
			setStatus("dub upgrade failed: " ~ dubErrorMessage(res));
		else
			setStatus("Dependencies upgraded.");
		loadPackages();
	}

	// A double click opens the manifest of the package
	void _onOpenManifest()
	{
		DubPackage pkg = selectedPackage();
		string dir = pkg.path;
		if (!dir.length && pkg.source == kSourceOnline)
		{
			// A package found online has no directory on this machine
			if (_wndPackage)
				_wndPackage.setText(pkg.name);
			setStatus(format("%s is not used by the project. Press Add to add it to %s.",
				pkg.name, _manifest.length ? baseName(_manifest) : "the manifest"));
			return;
		}
		if (!dir.length)
			dir = dirName(_manifest);
		if (!dir.length)
			return;

		string manifest = dubManifest(dir);
		if (!manifest.length)
			manifest = dir;
		OpenFileInSolution(manifest, 1);
	}
}

/////////////////////////////////////////////////////////////////////////////////
// Projects and manifests

// The projects of the solution that can have dub dependencies
DubProject[] enumDubProjects()
{
	DubProject[] projects;

	IVsSolution srpSolution = queryService!(IVsSolution)();
	if (!srpSolution)
		return projects;
	scope(exit) release(srpSolution);

	IEnumHierarchies pEnum;
	if (srpSolution.GetProjectEnum(EPF_LOADEDINSOLUTION, null, &pEnum) != S_OK)
		return projects;
	scope(exit) release(pEnum);

	IVsHierarchy pHierarchy;
	while (pEnum.Next(1, &pHierarchy, null) == S_OK)
	{
		scope(exit) release(pHierarchy);
		BSTR name;
		if (pHierarchy.GetCanonicalName(VSITEMID_ROOT, &name) == S_OK)
		{
			string file = detachBSTR(name);
			string ext = extension(file).toLower();
			if (ext == ".vcxproj" || ext == ".visualdproj")
			{
				DubProject prj;
				prj.file = file;
				prj.dir = dirName(file);
				prj.name = baseName(file);
				prj.manifest = dubManifest(prj.dir);
				projects ~= prj;
			}
		}
		pHierarchy = null;
	}

	sort!((ref a, ref b) => a.name < b.name)(projects);
	return projects;
}

// The dub manifest in the directory of a project
string dubManifest(string dir)
{
	if (!dir.length)
		return null;
	if (std.file.exists(dir ~ "\\dub.json"))
		return dir ~ "\\dub.json";
	if (std.file.exists(dir ~ "\\dub.sdl"))
		return dir ~ "\\dub.sdl";
	return null;
}

// The import paths and version identifiers that "dub describe" reports for the
// dependencies of the manifest of a project. They are added to the options of the
// D compiler and of dmdserver, so that the sources of the packages can be found.
struct DubDeps
{
	string[] importPaths;
	string[] versionIds;
}

// The result of resolveDubDeps, cached per project directory. The semantic project
// is reconfigured on every completion, tooltip or "Go to Definition" request, so
// running "dub describe" for each of them would make the IDE unusable; the result
// is cached and dub only runs again when the manifest or the lock file changed.
private struct DubDepsCache
{
	string   key;       // identifies the manifest and lock file the result came from
	bool     resolved;  // dub has run for this key
	DubDeps  deps;
}

private __gshared DubDepsCache[string] gDubDepsCache;  // by project directory
private __gshared Object gDubDepsSync = new Object;    // guards gDubDepsCache

// Identifies the manifest and the lock file of a project by their content, so the
// cache above is invalidated when either of them changed
private string dubDepsCacheKey(string dir)
{
	string key = normalizeDir(dir);
	foreach (f; ["dub.json", "dub.sdl", "dub.selections.json"])
	{
		string file = key ~ "\\" ~ f;
		if (std.file.exists(file))
		{
			try
				key ~= "\n" ~ cast(string) std.file.read(file);
			catch (Exception e)
				key ~= "\n<" ~ e.msg ~ ">";
		}
	}
	return key;
}

// Resolves the dub dependencies of the manifest in the dub directory, the directory
// that contains the dub.json or dub.sdl of the project. The compiler name ("LDC",
// "DMD" or empty) selects the dub executable. Returns empty if the directory has no
// manifest or if "dub describe" could not be run; the result (including a failure)
// is cached, see DubDepsCache.
DubDeps resolveDubDeps(string dubDir, string compiler)
{
	if (!dubDir.length || dubManifest(dubDir) is null)
		return DubDeps();

	// the cache and the dub invocations are serialized across threads; the language
	// service and the CTFE debugger may resolve the same project at the same time
	synchronized(gDubDepsSync)
		return resolveDubDepsCached(dubDir, compiler);
}

// resolves the dub dependencies; must be called with gDubDepsSync held
private DubDeps resolveDubDepsCached(string dubDir, string compiler)
{
	DubDeps deps;
	string key = dubDepsCacheKey(dubDir);
	if (auto cached = dubDir in gDubDepsCache)
		if (cached.resolved && cached.key == key)
			return cached.deps;

	string dubExe = findDubExe(compiler);

	// the import paths and the version identifiers of the packages, one per line
	DubResult res = runDub(dubExe, dubDir, ["describe", "--quiet", "--data-list", "--data", "import-paths"]);
	if (!res.ok())
		logCall("dub describe --data import-paths in " ~ dubDir ~ " failed: " ~ dubErrorMessage(res));
	else
		foreach (line; splitLines(res.output))
		{
			string s = strip(line);
			if (s.length)
				deps.importPaths.addunique(normalizeDir(s));
		}

	// only query the version identifiers if there are packages to ask about
	if (deps.importPaths.length)
	{
		res = runDub(dubExe, dubDir, ["describe", "--quiet", "--data-list", "--data", "versions"]);
		if (!res.ok())
			logCall("dub describe --data versions in " ~ dubDir ~ " failed: " ~ dubErrorMessage(res));
		else
			foreach (line; splitLines(res.output))
			{
				string s = strip(line);
				if (s.length)
					deps.versionIds.addunique(s);
			}
	}

	DubDepsCache entry;
	entry.key = key;
	entry.resolved = true;
	entry.deps = deps;
	gDubDepsCache[dubDir] = entry;
	return deps;
}

// Resolves the dub dependencies of the project cfg; the dependencies are resolved and
// cached by resolveDubDeps. The manifest is located as in Config.getDubCommandLine: the
// one tracked by the project, or the project directory if the project tracks none. The
// compiler (a ProjectOptions.compiler value) selects the dub executable.
DubDeps resolveDubDepsForConfig(Config cfg, ubyte compiler)
{
	string workdir = normalizeDir(cfg.GetProjectDir());
	string dubDir = workdir;
	if (auto dubfile = cfg.GetProject().findDubConfigFile())
		dubDir = makeFilenameAbsolute(dubfile.GetFilename(), workdir).dirName;
	string dubCompiler = compiler == Compiler.LDC ? "LDC" :
	                     compiler == Compiler.DMD ? "DMD" : null;
	return resolveDubDeps(dubDir, dubCompiler);
}

// Adds the import paths and version identifiers of the dub dependencies of the
// project to imp and versionIds; the dependencies are resolved and cached by
// resolveDubDeps.
void addDubDeps(Config cfg, ubyte compiler, ref string[] imp, ref string[] versionIds)
{
	DubDeps dubDeps = resolveDubDepsForConfig(cfg, compiler);
	imp.addunique(dubDeps.importPaths);
	versionIds.addunique(dubDeps.versionIds);
}

// Appends the dub dependencies of the project to a compiler command line as import
// path and version identifier options, with the flags of the given compiler
// (a ProjectOptions.compiler value), matching the build command lines in config.d:
// DMD and GDC take "-I"/"-version=" resp. "-fversion=", LDC takes "-I="/"-d-version=".
void addDubCompileFlags(Config cfg, ubyte compiler, ref string cmd)
{
	DubDeps dubDeps = resolveDubDepsForConfig(cfg, compiler);
	bool ldc = compiler == Compiler.LDC;
	bool gdc = compiler == Compiler.GDC;
	foreach (p; dubDeps.importPaths)
		cmd ~= ldc ? " -I=" ~ quoteNormalizeFilename(p)
			       : " -I" ~ quoteNormalizeFilename(p);
	foreach (v; dubDeps.versionIds)
		cmd ~= ldc ? " -d-version=" ~ v
		     : gdc ? " -fversion=" ~ v
			       : " -version=" ~ v;
}

// Whether any project of the solution uses dub
bool solutionHasDubManifest()
{
	foreach (prj; enumDubProjects())
		if (prj.manifest.length)
			return true;
	return false;
}

// Whether the "Dub Packages..." command applies to the current selection: a selected
// project needs a manifest itself, but if the selection is not a project (the "D"
// menu), any project of the solution may have one.
bool dubManifestInSelection()
{
	string file = getSelectedProjectFile();
	if (!file.length)
		return solutionHasDubManifest();
	foreach (prj; enumDubProjects())
		if (CompareFilenames(prj.file, file) == 0)
			return prj.manifest.length != 0;
	return false;   // the selected project cannot have dub dependencies
}

// Whether the commands "Dub Upgrade" and "Dub Refresh" apply to the current
// selection: they are implemented by the Visual D project hierarchy for its
// projects that use dub.
bool selectionUsesDub()
{
	string file = getSelectedProjectFile();
	if (!isVisualDProjectFile(file))
		return false;
	return dubManifest(dirName(file)).length != 0;
}
