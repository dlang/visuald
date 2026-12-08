// This file is part of Visual D
//
// Visual D integrates the D programming language into Visual Studio
// Copyright (c) 2012 by Rainer Schuetze, All Rights Reserved
//
// Distributed under the Boost Software License, Version 1.0.
// See accompanying file LICENSE_1_0.txt or copy at http://www.boost.org/LICENSE_1_0.txt

module vdc.dmdserver.semanalysis;

import vdc.dmdserver.dmdinit;
import vdc.dmdserver.dmderrors;
import vdc.dmdserver.semvisitor;
import vdc.ivdserver;

import dmd.arraytypes;
import dmd.cond;
import dmd.dmodule;
import dmd.dsymbol;
import dmd.dsymbolsem;
import dmd.errors;
import dmd.globals;
import dmd.identifier;
import dmd.location;
import dmd.mtype;
import dmd.semantic2;
import dmd.semantic3;
import dmd.visitor;
import dmd.root.string: toDString;
import dmd.root.stringtable;

import std.algorithm;
import std.path;
import std.conv;
import stdext.array;

// version = ReinitSemanticAll;

// debug version = traceGC;

__gshared AnalysisContext lastContext;

struct ModuleInfo
{
	Module parsedModule;
	Module semanticModule;

	Module createSemanticModule(bool resolve)
	{
		if (semanticModule)
			return semanticModule;
		Module m = cloneModule(parsedModule);
		m.importedFrom = m; // make module a root module
		semanticModule = m;
		if (resolve)
		{
			m.resolvePackage(); // adds module to Module.amodules (ignore return which could be module with same name)
			//Module.modules.insert(m);
		}
		return m;
	}
}

// context is kept as long as the options don't change
class AnalysisContext
{
	Options options;

	ModuleInfo[] modules;

	int findModuleInfo(Module parsedMod)
	{
		foreach (ref i, inf; modules)
			if (parsedMod is inf.parsedModule)
				return cast(int) i;
		return -1;
	}
	int findModuleInfo(const(char)[] filename)
	{
		foreach (ref i, inf; modules)
			if (filename == inf.parsedModule.srcfile.toString())
				return cast(int)i;
		return -1;
	}

	Module loadModuleHandler(const ref Loc location, IdentifierAtLoc[] packages, Identifier ident)
	{
		// only called if module not found in Module.amodules
	L_nextMod:
		foreach (ref mi; modules)
		{
			if (mi.parsedModule.ident != ident)
				continue L_nextMod;
			if (auto md = mi.parsedModule.md)
			{
				if (!md.packages || !packages)
					if (!md.packages && !packages)
						return mi.createSemanticModule(false);

				if (md.packages.length != packages.length)
					continue L_nextMod;
				for (size_t p = 0; p < packages.length; p++)
					if (cast(Identifier)md.packages[p] != packages[p])
						continue L_nextMod;
			}
			return mi.createSemanticModule(false);
		}

		return Module.loadFromFile(location, packages, ident, 1, 0); // enable doc comment parsing
	};
}

// is the module already added implicitly during semantic analysis?
Module findInAllModules(const(char)[] filename)
{
	foreach(m; Module.amodules)
	{
		if (m.srcfile.toString() == filename)
			return m;
	}
	return null;
}

void reinitSemanticModules()
{
	if (!lastContext)
		return;

	dmdReinit();

	// clear existing semantically analyzed modules
	foreach(ref mi; lastContext.modules)
		mi.semanticModule = null;

	// the grow policy in the GC seems to be bad for our use case, it grows indefinitly.
	// so run GC now as the all semantic data should be unreferenced
	import core.memory;
	auto stats = GC.stats();
	if (stats.usedSize > stats.freeSize)
	{
		GC.collect();
		version(traceGC)
		{
			__gshared bool dump = false; // to be modified in the debugger
			if (dump)
				dumpGC();
		}
	}
}

alias Mod = void*;
alias Typ = void*;
Mod asKey(Module m) { return cast(Mod)m; }
Typ asKey(Type t) { return cast(Typ)t; }

bool[Mod] findDependentModules(Module mod)
{
	// C++ classes don't work as AA keys
	bool[Mod] dependents;
	bool[Mod][Mod] importedBy;

	foreach(m; Module.amodules)
		foreach (Module mi; m.aimports)
			importedBy[mi.asKey][m.asKey] = true;

	if (mod.asKey !in importedBy)
		return null;

	// transitive closure
	for (int chg = 1; chg > 0; )
	{
		chg = 0;
		bool create_imp() scope { chg++; return true; }
		void update_imp(ref bool) scope {}
		foreach (m1, imps1; importedBy)
			foreach (m2, b2; imps1) // m1 imported by m2
				if (auto pimps2 = m2 in importedBy)
					foreach (m3, b3; *pimps2) // m2 imported by m3
						imps1.update(m3, &create_imp, &update_imp); // -> m1 imported by m3
	}

	return importedBy[mod.asKey];
}

bool[Typ] findDependentTypes(bool[Mod] deps)
{
	bool[Typ] depTypes;
	int isDependentType(const(StringValue!Type)* sv) nothrow scope
	{
		extern(C++) class DependentTypeVisitor : Visitor
		{
			alias visit = Visitor.visit;
			bool inDeps;

			override void visit(Type t)
			{
				if (!inDeps && t.asKey in depTypes)
					inDeps = true;
			}
			override void visit(TypeBasic t)
			{
				// avoid the lookup in visit(Type)
			}
			override void visit(TypeVector tv)
			{
				super.visit(tv);
				if (!inDeps)
					tv.basetype.accept(this);
			}
			override void visit(TypeNext tn)
			{
				super.visit(tn);
				if (!inDeps)
					tn.next.accept(this);
			}
			override void visit(TypeAArray taa)
			{
				super.visit(taa);
				if (!inDeps)
					taa.index.accept(this);
			}
			override void visit(TypeFunction tf)
			{
				super.visit(tf);
				if (!inDeps)
					foreach (i, fparam; tf.parameterList)
						fparam.type.accept(this);
			}
			override void visit(TypeTuple tt)
			{
				super.visit(tt);
				if (!inDeps && tt.arguments)
					foreach (arg; *tt.arguments)
						arg.type.accept(this);
			}
			override void visit(TypeStruct ts)
			{
				super.visit(ts);
				auto m = ts.sym.getModule();
				if (m.asKey in deps)
					inDeps = true;
			}
			override void visit(TypeClass tc)
			{
				super.visit(tc);
				auto m = tc.sym.getModule();
				if (m.asKey in deps)
					inDeps = true;
			}
			override void visit(TypeEnum te)
			{
				super.visit(te);
				auto m = te.sym.getModule();
				if (m.asKey in deps)
					inDeps = true;
			}
		}
		auto type = cast(Type)sv.value;
		scope vis = new DependentTypeVisitor;
		try
		{
			type.accept(vis);
			if (vis.inDeps)
				depTypes[type.asKey] = true;
		}
		catch(Exception e)
		{
			// Stringtype.apply wants this to be nothrow
		}
		return 0; // continue
	}
	Type.stringtable.opApply(&isDependentType);
	return depTypes;
}

bool invalidateDependents(AnalysisContext ctxt, Module mod)
{
	bool[Mod] deps = findDependentModules(mod);
	deps[mod.asKey] = true;

	for (size_t i = 0; i < Module.amodules.dim; )
		if (Module.amodules[i].asKey in deps)
			Module.amodules.remove(i);
		else
			i++;

	foreach(mv, b; deps)
	{
		auto m = cast(Module)mv;
		DsymbolTable dst;
		if (m.md)
			dst = Package.resolve(m.md.packages, null, null);
		else
			dst = Module.modules;

		version(GC) // needed for self-compilation
			if (dst.lookup(m.ident))
				dst.tab.aa.remove(cast(void*)m.ident);
	}

	foreach(ref mi; ctxt.modules)
		if (mi.semanticModule.asKey in deps)
			mi.semanticModule = null;

	auto depTypes = findDependentTypes(deps);
	foreach(type, b; depTypes)
		Type.stringtable.remove((cast(Type)type).deco.toDString);

	return true;
}

void runModuleSemantic(Module m)
{
	static if (build_for_version >= "2.112")
		alias M = dmd.dsymbolsem;
	else
		alias M = Module;

	Module.rootModule = m;
	m.importAll(null);
	m.dsymbolSemantic(null);
	M.runDeferredSemantic();
	m.semantic2(null);
	M.runDeferredSemantic2();
	m.semantic3(null);
	M.runDeferredSemantic3();
}

//
Module analyzeModule(Module parsedModule, const ref Options opts)
{
	int rootModuleIndex = -1;
	bool needsReinit = true;

	if (!lastContext)
		lastContext = new AnalysisContext;
	AnalysisContext ctxt = lastContext;

	size_t[] dependents;
	auto filename = parsedModule.srcfile.toString();
	int idx = ctxt.findModuleInfo(filename);
	if (ctxt.options == opts)
	{
		if (idx >= 0)
		{
			if (parsedModule !is ctxt.modules[idx].parsedModule)
			{
				// module updated, replace it
				ctxt.modules[idx].parsedModule = parsedModule;

				// TODO: only update dependent modules
				version(none) // too unstable
				{
					needsReinit = false;

					if (auto m = ctxt.modules[idx].semanticModule)
					{
						DsymbolTable dst;
						if (parsedModule.md)
							dst = Package.resolve(parsedModule.md.packages, null, null);
						else
							dst = Module.modules;
						auto mid = parsedModule.md ? parsedModule.md.id : parsedModule.ident;
						Dsymbol prev = dst.lookup(mid); // package handling?
						if (prev && prev != m)
							needsReinit = true;
						else
							invalidateDependents(ctxt, m);
					}
				}
				if (!needsReinit)
				{
					ctxt.modules[idx].semanticModule = null;
					ctxt.modules[idx].createSemanticModule(true);
				}
			}
			else
			{
				if (!ctxt.modules[idx].semanticModule)
				{
					auto m = ctxt.modules[idx].createSemanticModule(true);
				}
				needsReinit = false;
			}
			rootModuleIndex = idx;
		}
		else
		{
			ctxt.modules ~= ModuleInfo(parsedModule);
			rootModuleIndex = cast(int)(ctxt.modules.length - 1);

			// is the module already added implicitly during semantic analysis?
			auto ma = findInAllModules(filename);
			if (ma is null)
			{
				// if not, no other module depends on it, so just append
				auto m = ctxt.modules[rootModuleIndex].createSemanticModule(true);
				needsReinit = false;
			}
			else
			{
				// TODO: check if the same as m
				// auto m = ctxt.modules[rootModuleIndex].createSemanticModule();
				// m.importAll(null);
				// TODO: only update dependent modules
			}
		}
	}
	else
	{
		ctxt.options = opts;
		dmdSetupParams(opts);

		if (idx >= 0)
		{
			ctxt.modules[idx].parsedModule = parsedModule;
			rootModuleIndex = idx;
		}
		else
		{
			ctxt.modules ~= ModuleInfo(parsedModule);
			rootModuleIndex = cast(int)(ctxt.modules.length - 1);
		}
	}

	Module.loadModuleHandler = &ctxt.loadModuleHandler;

	if (needsReinit)
	{
		reinitSemanticModules();

		version(ReinitSemanticAll)
		{
			Module.rootModule = ctxt.modules[rootModuleIndex].semanticModule;

			foreach(ref mi; ctxt.modules)
				mi.createSemanticModule(true);

			foreach(ref mi; ctxt.modules)
				mi.semanticModule.importAll(null);
			foreach(ref mi; ctxt.modules)
				semantic(mi.semanticModule);

			return Module.rootModule;
		}
		else
		{
			// analyze other modules lazily
			ctxt.modules[rootModuleIndex].createSemanticModule(true);

			version(none) // do this lazily
				foreach(ref mi; ctxt.modules)
				{
					mi.semanticModule.importAll(null);
				}
		}
	}

	auto mi = ctxt.modules[rootModuleIndex];
	runModuleSemantic(mi.semanticModule);

	version(none)
	{
		foreach(i; dependents)
			ctxt.modules[i].createSemanticModule(true);
		foreach(i; dependents)
			ctxt.modules[i].semanticModule.importAll(null);
		foreach(i; dependents)
			semantic(ctxt.modules[i].semanticModule);
	}
	return Module.rootModule;
}

Module analyzeInvalidatedModule(bool findOnly)
{
	if (lastContext)
		foreach(mi; lastContext.modules)
			if (mi.parsedModule && !mi.semanticModule)
			{
				if (findOnly)
					return mi.parsedModule;
				else
					return analyzeModule(mi.parsedModule, lastContext.options);
			}
	return null;
}

debug
{
	auto __debugOverview(Identifier id)
	{
		try
		{
			return id ? id.toString : null;
		}
		catch(Throwable t)
		{
			return t.msg;
		}
	}
	auto __debugOverview(Dsymbol s)
	{
		try
		{
			return s ? s.toString : null;
		}
		catch(Throwable t)
		{
			return t.msg;
		}
	}
	auto __debugOverview(ref const Loc loc)
	{
		try
		{
			return loc.toChars();
		}
		catch(Throwable t)
		{
			return t.msg.ptr;
		}
	}
	auto __debugExpanded(ref const Loc loc)
	{
		struct S { const(char)* filename; int line; int col; }
		try
		{
			return S(loc.filename, loc.linnum, loc.charnum);
		}
		catch(Throwable t)
		{
			return S(t.msg.ptr, 0, 0);
		}
	}
}

ModuleInfo* findModuleInfo(const(char)[] filename)
{
	if (!lastContext)
		return null;
	int idx = lastContext.findModuleInfo(filename);
	if (idx < 0)
		return null;
	return &lastContext.modules[idx];
}

Module findParsedModule(const(char)[] filename)
{
	if (auto mi = findModuleInfo(filename))
		return mi.parsedModule;
	return null;
}

Module findAnalyzedModule(const(char)[] filename)
{
	if (auto mi = findModuleInfo(filename))
		return mi.semanticModule;
	return null;
}

////////////////////////////////////////////////////////////////
version (traceGC) import tracegc;

extern(C) int _CrtDumpMemoryLeaks();
extern(C) void dumpGC();
extern(Windows) void OutputDebugStringA(const(char)* lpOutputString);

bool hasPhobos;

string[] guessImportPaths()
{
	import std.file;

	string druntime = std.path.dirName(__FILE_FULL_PATH__) ~ r"\dmd\druntime\src";
	assert(std.file.exists(druntime ~ r"\object.d"));
	string phobos = r"c:\s\d\dlang\phobos"; // must have version matching compiler and runtime
	hasPhobos = std.file.exists(phobos ~ r"\std\stdio.d");
	return [ druntime, phobos ];

	foreach(patch; '0'..'3')
	{
		string path = r"c:\D\dmd-" ~ to!string(__VERSION__)[0..1] ~ "." ~ to!string(__VERSION__)[1..$] ~ "." ~ patch;
		if (std.file.exists(path ~ r"\src\druntime\import\object.d"))
			return [ druntime, path ~ r"\src\phobos" ];
		path ~= "-beta.1";
		if (std.file.exists(path ~ r"\src\druntime\import\object.d"))
			return [ druntime, path ~ r"\src\phobos" ];
		path = path[0..$-7] ~ "-rc.1";
		if (std.file.exists(path ~ r"\src\druntime\import\object.d"))
			return [ druntime, path ~ r"\src\phobos" ];
	}
	if (std.file.exists(r"c:\s\d\dlang\druntime\import\object.d"))
		return [ r"c:\s\d\dlang\druntime\import", r"c:\s\d\dlang\phobos" ];
	if (std.file.exists(r"c:\s\d\rainers\druntime\import\object.d"))
		return [ r"c:\s\d\rainers\druntime\import", r"c:\s\d\rainers\phobos" ];
	return [ r"c:\d\dmd2\src\druntime\import", r"c:\s\d\rainers\src\phobos" ];
}

string import_stdio() { return hasPhobos ? "import std.stdio;" : ""; }
string def_writeln() { return hasPhobos ? "" : q{
	void writeln(T...)(T args)
	{
		// infer same attributes
		static bool x;
		x = true;
		if (x) throw new Exception(null);
	}
};
}

unittest
{
	version(traceGC)
	{
		import core.memory;
		import std.stdio;
		GC.collect();
		writeGCStats();
		dumpGC();

		do_unittests();

		check_leaks();
	}
	else
		do_unittests();
}

static void assert_equal(S, T)(S s, T t)
{
	if (s == t)
		return;
	assert(false);
}

void do_unittests()
{
	import core.memory;

	dmdInit();
	dmdReinit();
	lastContext = null;

	Options opts;
	opts.predefineDefaultVersions = true;
	opts.x64 = true;
	opts.msvcrt = true;
	opts.warnings = true;
	opts.noDeprecated = true;
	opts.unittestOn = true;
	opts.importDirs = guessImportPaths();

	auto filename = "source.d";

	Module checkErrors(string src, string expected_err)
	{
		initErrorMessages(filename);
		Module parsedModule = createModuleFromText(filename, src);
		assert(parsedModule);
		Module m = analyzeModule(parsedModule, opts);
		auto err = getErrorMessages();
		auto other = getErrorMessages(true);
		if (expected_err == "<ignore>")
		{
			assert(err != "");
		}
		else
		{
			if (expected_err.endsWith("..."))
				assert_equal(err[0..min($, expected_err.length-3)], expected_err[0..$-3]);
			else
				assert_equal(err, expected_err);
			assert_equal(other, "");
		}
		return m;
	}

	void checkTip(Module analyzedModule, int line, int col, string expected_tip, bool addlinks = false, bool addSize = false)
	{
		string tip = findTip(analyzedModule, line, col, line, col + 1, addlinks, addSize);
		if (expected_tip.endsWith("..."))
			assert_equal(tip[0..min($, expected_tip.length-3)], expected_tip[0..$-3]);
		else
			assert_equal(tip, expected_tip);
	}

	void checkDefinition(Module analyzedModule, int line, int col, string expected_fname, int expected_line, int expected_col)
	{
		string file = findDefinition(analyzedModule, line, col);
		assert_equal(file, expected_fname);
		assert_equal(line, expected_line);
		assert_equal(col, expected_col);
	}

	void checkBinaryIsInLocations(string src, SourceLoc[] locs)
	{
		initErrorMessages(filename);
		Module parsedModule = createModuleFromText(filename, src);
		auto err = getErrorMessages();
		assert(err == null);
		assert(parsedModule);
		Loc[] locdata = findBinaryIsInLocations(parsedModule);
		assert(locdata.length == locs.length);
	L_nextLoc:
		foreach(i; 0 .. locdata.length)
		{
			// not listed twice
			foreach(ref loc; locdata[i+1 .. $])
				assert(locdata[i].linnum != loc.linnum || locdata[i].charnum != loc.charnum);
			// found in results
			foreach(ref loc; locs)
				if(locdata[i].linnum == loc.linnum && locdata[i].charnum == loc.charnum)
					continue L_nextLoc;
			assert(false);
		}
	}

	void checkExpansions(Module analyzedModule, int line, int col, string tok, string[] expected)
	{
		import std.algorithm, std.array;
		string[] expansions = findExpansions(analyzedModule, line, col, tok);
		expansions.sort();
		expected.sort();
		assert_equal(expansions.length, expected.length);
		for (size_t i = 0; i < expansions.length; i++)
			assert_equal(expansions[i].split(':')[0], expected[i]);
	}

	void checkIdentifierTypes(Module analyzedModule, IdTypePos[][string] expected)
	{
		static void assert_equalPositions(IdTypePos[] s, IdTypePos[] t)
		{
			assert_equal(s.length, t.length);
			assert_equal(s[0].type, t[0].type);
			foreach (i; 1.. s.length)
				assert_equal(s[i], t[i]);
		}
		import std.algorithm, std.array, std.string;
		auto idtypes = findIdentifierTypes(analyzedModule);
		assert_equal(idtypes.length, expected.length);
		auto ids = idtypes.keys();
		ids.sort();
		foreach (i, id; ids)
			assert_equalPositions(idtypes[id], expected[id]);
	}

	static struct TextPos
	{
		int line;
		int column;
	}
	void checkReferences(Module analyzedModule, int line, int col, TextPos[] expected)
	{
		import std.algorithm, std.array, std.string;
		auto refs = findReferencesInModule(analyzedModule, line, col);
		assert_equal(refs.length, expected.length);
		refs.sort!("a.loc.linnum < b.loc.linnum")();
		for (size_t i = 0; i < refs.length; i++)
		{
			assert_equal(refs[i].loc.linnum, expected[i].line);
			assert_equal(refs[i].loc.charnum, expected[i].column);
		}
	}

	void dumpAST(Module mod)
	{
		import dmd.common.outbuffer;
		import dmd.hdrgen;
		auto buf = OutBuffer();
		buf.doindent = 1;
		moduleToBuffer(buf, false, mod);

		OutputDebugStringA(buf.peekChars);
	}

	string source;
	Module m;
	source = q{
		__VERSION__
	};
	string ver = select_by_version("", "2112L",
								   "2.113", "2113L",
								   "2.114", "2114L");
	m = checkErrors(source, "2,2,2,3:Error: declaration expected, not `" ~ver ~ "`\n");

	source = q{
		int main()
		{
			return abc;
		}
	};
	m = checkErrors(source, "4,10,4,11:Error: undefined identifier `abc`\n");

	bool hasPhobos = false;
	string import_stdio = hasPhobos ? "import std.stdio;" : "";
	string def_writeln = hasPhobos ? "" : q{
		void writeln(T...)(T args)
		{
			// infer same attributes
			static bool x;
			x = true;
			if (x) throw new Exception(null);
		};
	};

	source = "\n" ~ import_stdio ~ q{
		int main(string[] args)
		{
			int xyz = 7;                // Line 5
			writeln(1, 2, 3);
			return xyz;
		}
	} ~ def_writeln;
	m = checkErrors(source, "");

	string stdio = hasPhobos ? "std.stdio" : "source";
	checkTip(m, 5, 8, "(local variable) `int xyz`");
	checkTip(m, 5, 10, "(local variable) `int xyz`");
	checkTip(m, 6, 4, "`void " ~ stdio ~ ".writeln!(int, int, int)(int __param_0, int __param_1, int __param_2) @safe`...");
	checkTip(m, 5, 11, "");
	checkTip(m, 6, 8, "`void " ~ stdio ~ ".writeln!(int, int, int)(int __param_0, int __param_1, int __param_2) @safe`...");
	checkTip(m, 7, 11, "(local variable) `int xyz`");

	checkDefinition(m, 7, 11, "source.d", 5, 8); // xyz
	if (hasPhobos)
		checkDefinition(m, 2, 14, opts.importDirs[1] ~ r"\std\stdio.d", 0, 1); // std.stdio

	//checkTypeIdentifiers(source);

	source =
	q{	module pkg.source;               // Line 1
		int main(in string[] args)
		in(args.length > 1) in{ assert(args.length > 1); }
		do {
			static if(is(typeof(args[0]) : string)) { // Line 5
				if (args[0] is args[1]) {}
				else if (args[1] !is args[0]) {}
			}
			int[string] aa;
			if (auto p = args[0] in aa)  // Line 10
				if (auto q = args[1] !in aa) {}
			return 0;
		}
		static if(is(bool))
			bool t = null is null;       // Line 15
		else
			bool f = 0 in [1:1];

		enum EE { E1 = 3, E2 }
		void foo()                       // Line 20
		{
			auto ee = EE.E1;
		}
		import core.cpuid : cpu_vendor = vendor, processor;
		import cpuid = core.cpuid;       // Line 25
		string cpu_info()
		{
			return cpu_vendor ~ " " ~ processor;
		}
	};
	checkBinaryIsInLocations(source, [SourceLoc(null, 6, 17), SourceLoc(null, 7, 23),
									  SourceLoc(null, 10, 25), SourceLoc(null, 11, 26),
									  SourceLoc(null, 15, 18), SourceLoc(null, 17, 15)]);

	m = checkErrors(source, "");

	checkTip(m,  2, 24, "(parameter) `const(string[]) args`"); // function arg
	checkTip(m,  3,  6, "(parameter) `const(string[]) args`"); // in contract
	checkTip(m,  3, 34, "(parameter) `const(string[]) args`"); // in contract
	checkTip(m,  5, 24, "(parameter) `const(string[]) args`"); // static if is typeof expression
	checkTip(m,  6, 10, "(parameter) `const(string[]) args`"); // if expression
	checkTip(m, 11, 21, "(parameter) `const(string[]) args`"); // !in expression

	checkTip(m, 10, 13, "(local variable) `int* p`");
	checkTip(m, 10, 17, "(parameter) `const(string[]) args`"); // in expression
	checkTip(m, 10, 28, "(local variable) `int[string] aa`");

	checkReferences(m, 10, 13, [TextPos(10,13)]); // p

	checkTip(m, 19,  9, "(enum) `pkg.source.EE`"); // enum EE
	checkTip(m, 19, 13, "(enum value) `pkg.source.EE.E1 = 3`"); // enum E1
	checkTip(m, 19, 21, "(enum value) `pkg.source.EE.E2 = 4`"); // enum E2
	checkTip(m, 22, 14, "(enum) `pkg.source.EE`"); // enum EE
	checkTip(m, 22, 17, "(enum value) `pkg.source.EE.E1 = 3`"); // enum E1

	checkTip(m,  1,  9, "(package) `pkg`");
	checkTip(m,  1, 13, "(module) `pkg.source`");
	checkTip(m, 24, 10, "(package) `core`");
	checkTip(m, 24, 15, "(module) `core.cpuid`\n...");
	checkTip(m, 24, 23, "(alias) `pkg.source.cpu_vendor = string core.cpuid.vendor() pure nothrow @nogc @property @trusted`");
	checkTip(m, 24, 36, "(alias) `pkg.source.cpu_vendor = string core.cpuid.vendor() pure nothrow @nogc @property @trusted`");
	checkTip(m, 24, 44, "(alias) `pkg.source.processor = string core.cpuid.processor() pure nothrow @nogc @property @trusted`");
	checkTip(m, 28, 11, "`string core.cpuid.vendor() pure nothrow @nogc @property @trusted`\n...");

	source =
	q{                                   // Line 1
		struct S
		{
			int field1 = 3;
			static long stat1 = 7;       // Line 5
			int fun(int par) { return field1 + par; }
		}
		void foo()
		{
			S anS;                       // Line 10
			int x = anS.fun(1);
		}
		int fun(S s)
		{
			auto p = new S(1);           // Line 15
			auto seven = S.stat1;
			return s.field1;
		}
	};
	m = checkErrors(source, "");

	checkTip(m,  2, 10, "(struct) `source.S`");
	checkTip(m,  2, 10, "(struct) `source.S`\nSize: 4, Alignment: 4", false, true);
	checkTip(m,  4,  8, "(field) `int source.S.field1`");
	checkTip(m,  6,  8, "`int source.S.fun(int par)`");
	checkTip(m,  6, 16, "(parameter) `int par`");
	checkTip(m,  6, 30, "(field) `int source.S.field1`");
	checkTip(m,  6, 39, "(parameter) `int par`");

	checkTip(m, 10,  4, "(struct) `source.S`");
	checkTip(m, 10,  6, "(local variable) `source.S anS`");
	checkTip(m, 11, 12, "(local variable) `source.S anS`");
	checkTip(m, 11, 16, "`int source.S.fun(int par)`");

	checkTip(m, 13, 11, "(struct) `source.S`");
	checkTip(m, 16, 19, "(thread local global) `long source.S.stat1`");
	checkTip(m, 16, 17, "(struct) `source.S`");

	checkDefinition(m, 11, 16, "source.d", 6, 8);  // fun
	checkDefinition(m, 15, 17, "source.d", 2, 10); // S

	source =
	q{                                   // Line 1
		class C
		{
			int field1 = 3;
			static long stat1 = 7;       // Line 5
			int fun(int par) { return field1 + par; }
		}
		void foo()
		{
			C aC = new C;                // Line 10
			int x = aC.fun(1);
		}
		int fun(C c)
		{
			auto p = new C();            // Line 15
			auto seven = C.stat1;
			return c.field1;
		}
	};
	m = checkErrors(source, "");

	checkTip(m,  2,  9, "(class) `source.C`");
	checkTip(m,  4,  8, "(field) `int source.C.field1`");
	checkTip(m,  6,  8, "`int source.C.fun(int par)`");
	checkTip(m,  6, 16, "(parameter) `int par`");
	checkTip(m,  6, 30, "(field) `int source.C.field1`");
	checkTip(m,  6, 39, "(parameter) `int par`");

	checkTip(m, 10,  4, "(class) `source.C`");
	checkTip(m, 10, 15, "(class) `source.C`");
	checkTip(m, 10,  6, "(local variable) `source.C aC`");
	checkTip(m, 11, 12, "(local variable) `source.C aC`");
	checkTip(m, 11, 16, "`int source.C.fun(int par)`");

	checkTip(m, 13, 11, "(class) `source.C`");
	checkTip(m, 16, 19, "(thread local global) `long source.C.stat1`");
	checkTip(m, 16, 17, "(class) `source.C`");

	checkDefinition(m, 11, 16, "source.d", 6, 8);  // fun
	checkDefinition(m, 15, 17, "source.d", 2, 9);  // C

	checkTip(m,  2,  9, "(class) `#<source#source.d#>.#<C#source.d,2,9#>`", true);
	checkTip(m,  4,  8, "(field) `int #<source#source.d#>.#<C#source.d,2,9#>.#<field1#source.d,4,8#>`", true);
	checkTip(m,  6,  8, "`int #<source#source.d#>.#<C#source.d,2,9#>.#<fun#source.d,6,8#>(int par)`", true);
	checkTip(m,  6, 16, "(parameter) `int par`", true);

	// enum value
	source =
	q{                                   // Line 1
		enum TTT = 9;
		void fun(int y = TTT)
		{
			int x = TTT;                // Line 5
			static assert(msg.length == 4);
		}
		static assert(TTT == 9, msg);   // compiler doesn't analyze the msg if the assert passes
		enum msg = "fail";
	};
	m = checkErrors(source, "");

	checkTip(m,  2,  8, "(constant) `int source.TTT = 9`");
	checkTip(m,  5, 13, "(constant) `int source.TTT = 9`");
	checkTip(m,  3, 20, "(constant) `int source.TTT = 9`");
	checkTip(m,  6, 18, "(constant) `string source.msg = \"fail\"`");
	checkTip(m,  6, 22, "(constant) `ulong \"fail\".length = 4LU`"); // string.length?
	checkTip(m,  8, 17, "(constant) `int source.TTT = 9`");
	checkTip(m,  8, 17, "(constant) `int source.TTT = 9`");
	checkTip(m,  9,  8, "(constant) `string source.msg = \"fail\"`");

	// template struct without instances
	source =
	q{                                   // Line 1
		struct ST(T)
		{
			T ST;
		}
	};
	m = checkErrors(source, "");

	checkTip(m,  2, 10, "(struct) `source.ST(T)`");
	checkTip(m,  4,  4, "(unresolved type) `T`");
	checkTip(m,  4,  6, "`T ST`");

	source =
	q{                                   // Line 1
		inout(Exception) foo(inout(char)* ptr)
		{
			int x = 1;
			try
			{
				x++;
			}
			catch(Exception e)
			{                            // Line 10
				auto err = cast(Error) e;
				Exception* pe = &e;
				const(Exception*) cpe = &e;
				throw new Error("unexpected");
			}                            // Line 15
			catch(Throwable)
			{}
			finally
			{
				x = 0;
			}
			return null;
		}
	};
	m = checkErrors(source, "");

	checkTip(m,  9,  20, "(local variable) `object.Exception e`");
	checkTip(m,  9,  10, "(class) `object.Exception`\n...");
	checkTip(m,  11, 21, "(class) `object.Error`\n...");
	checkTip(m,  12,  5, "(class) `object.Exception`\n...");
	checkTip(m,  13, 11, "(class) `object.Exception`\n...");
	checkTip(m,   2,  9, "(class) `object.Exception`\n...");
	checkTip(m,  16, 10, "(class) `object.Throwable`\n...");

	source =
	q{                                   // Line 1
		struct S
		{
			int field1 = 1;
			int field2 = 2;              // Line 5
			int fun(int par) { return field1 + par; }
			int more = 3;
		}
		void foo()
		{                                // Line 10
			S anS;
			int x = anS.f(1);
			int y = anS.
		}
	};
	m = checkErrors(source,
		"14,2,14,3:Error: identifier or `new` expected following `.`, not `}`\n" ~
		"14,2,14,3:Error: semicolon needed to end declaration of `y`, instead of `}`\a" ~
		"source.d(13): `y` declared here\n" ~
		"12,15,12,16:Error: no property `f` for `anS` of type `source.S`\a" ~
		"source.d(2): struct `S` defined here\n");
	//dumpAST(m);
	string[] structProperties = [ "init", "sizeof", "alignof", "mangleof", "stringof", "tupleof" ];
	checkExpansions(m, 12, 16, "f", [ "field1", "field2", "fun" ]);
	checkExpansions(m, 13, 16, "", [ "field1", "field2", "fun", "more" ] ~ structProperties);
	checkExpansions(m, 13, 13, "an", [ "anS" ]);

	source =
	q{                                   // Line 1
		struct S
		{
			int field1 = 1;
			int field2 = 2;              // Line 5
			int fun(int par) { return field1 + par; }
			int more = 3;
		}
		int foo()
		{                                // Line 10
			S anS;
			if (anS.fool == 1) {}
			return fok;
		}
	};
	m = checkErrors(source,
					"12,11,12,12:Error: no property `fool` for `anS` of type `source.S`\a" ~
					"source.d(9): did you mean function `foo`?\a" ~
					"source.d(2): struct `S` defined here\n" ~
					"13,10,13,11:Error: undefined identifier `fok`, did you mean function `foo`?\n");
	//dumpAST(m);
	checkExpansions(m, 12, 12, "f", [ "field1", "field2", "fun" ]);
	checkExpansions(m, 13, 11, "f", [ "foo" ]);

	source =
	q{                                   // Line 1
		class C
		{
			int toDebug() { return 0; }
		}                                // Line 5
		void foo()
		{
			C c = new C;
			c.toString();
			if (c.toDebug()) {}          // Line 10
		}
	};
	m = checkErrors(source, "");
	checkExpansions(m,  9,  6, "to", [ "toString", "toHash", "toDebug" ]);
	checkExpansions(m, 10, 10, "to", [ "toString", "toHash", "toDebug" ]);

	source =
	q{                                   // Line 1
		class C
		{
			int toDebug() { return 0; }
		}                                // Line 5
		void foo()
		{
			C c = new C;
			if (c.to
		}                                // Line 10
	};
	m = checkErrors(source, "10,2,10,3:Error: missing closing `)` after `if (c.to`\n" ~
							"10,2,10,3:Error: found `}` instead of statement\n...");
	checkExpansions(m,  9,  10, "to", [ "toString", "toHash", "toDebug" ]);
	checkExpansions(m,  9,  8, "c", [ "c", "capacity", "clear" ]);

	source =
	q{                                   // Line 1
		inout(void)* f10063(inout void* p) pure
		{
			return p;
		}                                // Line 5
		immutable(void)* g10063(inout int* p) pure
		{
			return f10063(p);
		}
	};
	m = checkErrors(source, "8,16,8,17:Error: return value `f10063(cast(inout(void*))p)` of type `inout(void)*` does not match return type `immutable(void)*`, and cannot be implicitly converted\n");
	checkExpansions(m,  8,  11, "f1", [ "f10063" ]);

	source =
	q{                                   // Line 1
		int foo()
		{
			for
			return 1;                    // Line 5
		}
	};
	m = checkErrors(source, "<ignore>");
	checkExpansions(m,  4,  4, "fo", [ "foo" ]);

	source =
	q{                                   // Line 1
		enum Compiler
		{
			DMD,
			GDC,                         // Line 5
			LDC
		}
		C
	};
	m = checkErrors(source, "<ignore>");
	checkExpansions(m,  8,  3, "C", [ "Compiler", "ClassInfo" ]);

	source =
	q{                                   // Line 1
		enum Compiler
		{
			DMD,
			GDC,                         // Line 5
			LDC
		}
		auto cc = Comp
	};
	m = checkErrors(source, "<ignore>");
	checkExpansions(m,  8,  13, "Comp", [ "Compiler" ]);

	source =
	q{                                   // Line 1
		enum Compiler
		{
			DMD,
			GDC,                         // Line 5
			LDC
		}
		auto cc = Compiler.
	};
	m = checkErrors(source, "<ignore>");
	string[] enumProperties = [ "init", "sizeof", "alignof", "mangleof", "stringof", "min", "max" ];
	checkExpansions(m,  8,  22, "", [ "DMD", "GDC", "LDC" ] ~ enumProperties);

	source =
	q{                                   // Line 1
		struct Task
		{
			enum Compiler { DMD, GDC, LDC }
			Com                          // Line 5
		}
	};
	m = checkErrors(source, "<ignore>");
	checkExpansions(m,  5,  4, "Com", [ "Compiler" ]);

	source =
	q{                                   // Line 1
		struct Task
		{
			enum Compiler { DMD, GDC, LDC }
			void foo(int x)              // Line 5
			{
				if (x == Compiler.DMD)
				{}
			}
			int member;                  // Line 10
		}
		const eComp = Task.Compiler.DMD;
		const Task aTask;
		const aComp = aTask.Compiler.DMD;
		struct Proc                      // Line 15
		{
			Task task;
		}
		void run()
		{                                // Line 20
			Proc proc;
			proc.task.member = 3;
			Proc* pproc = &proc;
			pproc.task.member = 1;
		}
	};
	m = checkErrors(source, "");
	checkExpansions(m,  7, 23, "", [ "DMD", "GDC", "LDC" ] ~ enumProperties);
	checkExpansions(m, 10,  1, "C", [ "Compiler", "ClassInfo" ]);
	checkExpansions(m, 10,  1, "Ob", [ "Object" ]);
	checkExpansions(m, 12, 22, "C", [ "Compiler" ]);
	checkExpansions(m, 12, 31, "D", [ "DMD" ]);
	checkExpansions(m, 14, 23, "C", [ "Compiler" ]);
	checkExpansions(m, 14, 32, "D", [ "DMD" ]);
	checkExpansions(m, 22, 14, "m", [ "member", "mangleof" ]);
	checkExpansions(m, 24, 11, "t", [ "task", "tupleof" ]);

	source =
	q{                                   // Line 1
		void checkOverlappedFields()
		{
			foreach (loop; 0 .. 10)
			{                            // Line 5
				const vd1 = true;
			}
			for (int loop2; loop2 < 10; loop2++)
			{
				const vd2 = true;        // Line 10
			}
			static foreach (loop3; 0 .. 10)
			{
				mixin("bool m" ~ ('0' + loop3) ~ " = true;");
			}                            // Line 15
			if (auto ifvar = null)
			{
				const vd3 = true;
			}
			else                         // Line 20
			{
				const vd4 = true;
			}
			while (m1 == m2)
			{                            // Line 25
				const vd5 = true;
			}
			do {
				const vd6 = true;
			}                            // Line 30
			while (m3 == m4);
			struct S { int sm1, sm2; } S anS;
			with(anS)
			{
			}                            // Line 35
			struct T { int sm3; S _s; alias _s this; } T aT;
			aT.sm1 = 3;
			with(aT)
			{
			}                            // Line 40
		}
		bool smglob;
		bool vdglob;
	};
	m = checkErrors(source, "");
	checkExpansions(m,  7, 1, "vd", [ "vdglob", "vd1" ]);
	checkExpansions(m,  7, 1, "lo", [ "loop" ]);
	checkExpansions(m, 11, 1, "vd", [ "vdglob", "vd2" ]);
	checkExpansions(m, 11, 1, "lo", [ "loop2" ]);
	checkExpansions(m, 16, 1, "m", [ "m0", "m1", "m2", "m3", "m4", "m5", "m6", "m7", "m8", "m9" ]);
	checkExpansions(m, 19, 1, "vd", [ "vdglob", "vd3" ]);
	checkExpansions(m, 19, 1, "if", [ "ifvar" ]);
	checkExpansions(m, 23, 1, "vd", [ "vdglob", "vd4" ]);
	checkExpansions(m, 23, 1, "if", []);
	checkExpansions(m, 27, 1, "vd", [ "vdglob", "vd5" ]);
	checkExpansions(m, 30, 1, "vd", [ "vdglob", "vd6" ]);
	checkExpansions(m, 35, 1, "sm", [ "sm1", "sm2", "smglob" ]);
	checkExpansions(m, 37, 7, "sm", [ "sm1", "sm2", "sm3" ]);
	checkExpansions(m, 40, 1, "sm", [ "sm1", "sm2", "sm3", "smglob" ]);

	source =
	q{                                   // Line 1
		struct Options
		{
			uint restartMemThreshold;
		}

		class DMDServer
		{
			Options mOptions;

			int UpdateModule()
			{
				if (mOptions.restartMemThreshold) // Line 13
				{
					mOptions.
				}
				mOptions.
					mOpt
				return 0;
			}
		}
	};
	m = checkErrors(source, "<ignore>");
	checkExpansions(m,  13, 20, "", [ "restartMemThreshold" ] ~ structProperties);
	checkExpansions(m,  15, 15, "", [ "restartMemThreshold" ] ~ structProperties);
	checkExpansions(m,  17, 14, "", [ "restartMemThreshold" ] ~ structProperties);

	source =
	q{                                   // Line 1
		void fun()
		{
			const(char)[] str = "Hello D World!\n";
			size_t a;                    // Line 5
			a = str.len;
			auto b = str.
			size_t x = 3;
		}
	};
	m = checkErrors(source, "<ignore>");
	checkExpansions(m,  6, 12, "len", [ "length" ]);
	checkExpansions(m,  7, 17, "l", [ "length" ]);

	source =
	q{                                   // Line 1
		enum { val_1, val_2, val_3 }
		int fun(int i)
		{
			switch(i) {                  // Line 5
				case val_1: return val_3;
				default: break;
			}
			/+
			switch(i) {
				case val_1: return val_3;
				case val_: return val_2; // Line 10
				case val_
			}
			switch(i) {
				case val_1, val_2: return val_3;
				case val_3 .. 100:       // Line 15
			}
			+/
			return val_;
		}
	};
	m = checkErrors(source, "<ignore>");
	checkExpansions(m,  6, 10, "val_", [ "val_1", "val_2", "val_3" ]);
	checkExpansions(m,  10, 10, "val_", [ "val_1", "val_2", "val_3" ]);
	checkExpansions(m,  14, 17, "val_", [ "val_1", "val_2", "val_3" ]);
	checkExpansions(m,  15, 10, "val_", [ "val_1", "val_2", "val_3" ]);

	source =
	q{                                   // Line 1
		struct S
		{
			int fun(int par) { return par; }
		}                                // Line 5
		void fun(int rec)
		{
			S anS;
			int x = anS.fun(1);
			if (rec)                     // Line 10
				fun(false);
		}
	};
	m = checkErrors(source, "");

	IdTypePos[][string] exp = [
		"S":   [ IdTypePos(TypeReferenceKind.Struct) ],
		"x":   [ IdTypePos(TypeReferenceKind.LocalVariable) ],
		"anS": [ IdTypePos(TypeReferenceKind.LocalVariable) ],
		"rec": [ IdTypePos(TypeReferenceKind.ParameterVariable) ],
		"par": [ IdTypePos(TypeReferenceKind.ParameterVariable) ],
		"fun": [ IdTypePos(TypeReferenceKind.Method),
		         IdTypePos(TypeReferenceKind.Function, 6, 8),
		         IdTypePos(TypeReferenceKind.Method, 9, 16),
		         IdTypePos(TypeReferenceKind.Function, 11, 5)],
	];
	checkIdentifierTypes(m, exp);

	// references
	source =
	q{                                   // Line 1
		struct S
		{
			int fun(int par) { return par; }
			int foo() { return fun(1); } // Line 5
		}
		void fun(int rec)
		{
			S anS;
			int x = anS.fun(1);          // Line 10
			if (rec) fun(false);
		}
	};
	m = checkErrors(source, "");

	checkReferences(m, 4, 8, [TextPos(4,8), TextPos(5, 23), TextPos(10, 16)]); // fun

	// foreach lowered to for
	source = q{                          // Line 1
		import std.range;
		int fun(int rec)
		{
			int sum = 0;                 // Line 5
			foreach(i; iota(0, rec))
				sum += i;
			return sum;
		}
	};
	if (hasPhobos)
	{
		m = checkErrors(source, "");
		//dumpAST(m);

		checkTip(m, 6, 12, "(local variable) `int i`");
		checkTip(m, 7, 5, "(local variable) `int sum`");
		checkTip(m, 7, 12, "(local variable) `int i`");
	}

	source = q{
		import std.array;
		void main()
		{
			auto s = split("abc", "b");                // Line 5
			auto t = split(
		}
	};
	if (hasPhobos)
	{
		m = checkErrors(source, "<ignore>");
		// todo: deal with "ditto"
		checkTip(m, 5, 13, "`string[] std.array.split!(string, string)(string range, string sep) pure nothrow @safe`\n\nditto");
		checkTip(m, 6, 13, "(template function) `std.array.split(S)(S s) if (isSomeString!S)`");
	}

	source = q{                          // Line 1
		enum TOK : ubyte
		{
			reserved,
			leftParentheses,             // Line 5
			rightParentheses, /// right parent doc
		}
		void foo(TOK op)
		{
			if (op == TOK.leftParentheses) {}   // Line 10
		}
		class Base : Object
		{
			this(TOK op, size_t sz) {}
		}                                // Line 15
		/// right base doc
		class RightBase : Base
		{
			this()
			{                            // Line 20
				super(TOK.rightParentheses, RightBase.sizeof);
			}
		}
		TOK[Base] mapBaseTOK;

		c_long testcase(int op)
		{
			switch(op)
			{   // from object.d
				case TypeInfo_Class.ClassFlags.isCOMclass:       // Line 30
				case TypeInfo_Class.ClassFlags.noPointers:
				default:
					break;
			}
			return 0;
		}
		import core.stdc.config;
	};
	m = checkErrors(source, "");
	//dumpAST(m);

	checkTip(m, 10,  8, "(parameter) `source.TOK op`");
	checkTip(m, 10, 14, "(enum) `source.TOK`");
	checkTip(m, 10, 18, "(enum value) `source.TOK.leftParentheses = 1`");
	checkTip(m, 21, 11, "(enum) `source.TOK`");
	checkTip(m, 21, 15, "(enum value) `source.TOK.rightParentheses = 2`");
	checkTip(m, 21, 33, "(class) `source.RightBase`\n\nright base doc");
	checkTip(m, 21, 33, "(class) `source.RightBase`\n\nright base doc\nSize: 16, Alignment: 8", false, true); // x64 only
	checkTip(m, 24, 19, "(thread local global) `source.TOK[source.Base] source.mapBaseTOK`");
	checkTip(m, 24,  7, "(class) `source.Base`");
	checkTip(m, 24,  3, "(enum) `source.TOK`");
	checkTip(m, 30, 10, "(class) `object.TypeInfo_Class`\n...");
	checkTip(m, 30, 25, "(enum) `object.TypeInfo_Class.ClassFlags`");
	checkTip(m, 30, 36, "(enum value) `object.TypeInfo_Class.ClassFlags.isCOMclass = cast(ushort)1u`");
	checkTip(m, 21, 43, "(constant) `ulong source.RightBase.sizeof = 8LU`");

	IdTypePos[][string] exp2 = [
		"size_t":           [ IdTypePos(TypeReferenceKind.Alias) ],
		"Base":             [ IdTypePos(TypeReferenceKind.Class) ],
		"mapBaseTOK":       [ IdTypePos(TypeReferenceKind.TLSVariable) ],
		"TOK":              [ IdTypePos(TypeReferenceKind.Enum) ],
		"testcase":         [ IdTypePos(TypeReferenceKind.Function) ],
		"rightParentheses": [ IdTypePos(TypeReferenceKind.EnumValue) ],
		"__ctor":           [ IdTypePos(TypeReferenceKind.Method) ],
		"sz":               [ IdTypePos(TypeReferenceKind.ParameterVariable) ],
		"RightBase":        [ IdTypePos(TypeReferenceKind.Class) ],
		"foo":              [ IdTypePos(TypeReferenceKind.Function) ],
		"leftParentheses":  [ IdTypePos(TypeReferenceKind.EnumValue) ],
		"op":               [ IdTypePos(TypeReferenceKind.ParameterVariable) ],
		"reserved":         [ IdTypePos(TypeReferenceKind.EnumValue) ],
		"noPointers":       [ IdTypePos(TypeReferenceKind.EnumValue) ],
		"isCOMclass":       [ IdTypePos(TypeReferenceKind.EnumValue) ],
		"TypeInfo_Class":   [ IdTypePos(TypeReferenceKind.Class) ],
		"ClassFlags":       [ IdTypePos(TypeReferenceKind.Enum) ],
		"Object":           [ IdTypePos(TypeReferenceKind.Class) ],
		"core":             [ IdTypePos(TypeReferenceKind.Package) ],
		"stdc":             [ IdTypePos(TypeReferenceKind.Package) ],
		"config":           [ IdTypePos(TypeReferenceKind.Module) ],
		"c_long":           [ IdTypePos(TypeReferenceKind.Alias) ],
		"sizeof":           [ IdTypePos(TypeReferenceKind.Constant) ],
	];
	checkIdentifierTypes(m, exp2);

	source = q{                          // Line 1
		/**********************************
		* Read line from `stdin`.
		*/
		S readln(S = string)(dchar terminator = '\n')
		{
			return null;
		}
		void foo()
		{                                // Line 10
			cast(void)readln();
		}
	};
	m = checkErrors(source, "");
	checkTip(m, 11,  14, "`string source.readln!string(dchar terminator = '\\n') pure nothrow @nogc @safe`"
			 ~ "\n\nRead line from `stdin`.");

	source = q{                          // Line 1
		import std.stdio;
		void foo()
		{
			cast(void)readln();          // Line 5
		}
	};
	if (hasPhobos)
	{
		m = checkErrors(source, "");
		checkTip(m, 5,  14, "`string std.stdio.readln!string(dchar terminator = '\\n') @system`"
				 ~ "\n\nRead line from `stdin`...");
	}

	// string expressions with concat
	source = q{
		void fun()
		{
			string cmd = "cmd";
			bool isX86_64 = true;        // Line 5
			cmd = "pushd .\n" ~ `call vcvarsall.bat ` ~ (isX86_64 ? "amd64" : "x86") ~ "\n" ~ "popd\n" ~ cmd;
		}
	};
	m = checkErrors(source, "");
	//dumpAST(m);

	checkTip(m,  6, 49, "(local variable) `bool isX86_64`");
	checkTip(m,  6, 97, "(local variable) `string cmd`");

	// alias
	source = q{
		enum EE = 3;
		alias EE E1;
		alias E2 = EE;
		alias ET(T) = E1;   // Line 5
		alias ETint = ET!int;
		enum Enum { En1, En2 }
		alias En1 = Enum.En1;
		alias T1 = size_t;
	};
	m = checkErrors(source, "");
	//dumpAST(m);

	checkTip(m,  2,  8, "(constant) `int source.EE = 3`");
	checkTip(m,  3,  9, "(constant) `int source.EE = 3`");
	checkTip(m,  3, 12, "(alias constant) `source.E1 = int source.EE = 3`");
	checkTip(m,  4,  9, "(alias constant) `source.E2 = int source.EE = 3`");
	checkTip(m,  4, 14, "(constant) `int source.EE = 3`");
	checkTip(m,  5,  9, "(alias constant) `source.ET!int = int source.EE = 3`");
	checkTip(m,  6,  9, "(alias constant) `source.ETint = int source.EE = 3`");
	checkTip(m,  9,  9, "(alias) `source.T1 = ulong`");

	checkReferences(m, 7, 15, [TextPos(7,15), TextPos(8, 20)]); // En1

	exp2 = [
		"EE":               [ IdTypePos(TypeReferenceKind.Constant) ],
		"E1":               [ IdTypePos(TypeReferenceKind.Alias) ],
		"E2":               [ IdTypePos(TypeReferenceKind.Alias) ],
		"ET":               [ IdTypePos(TypeReferenceKind.Alias) ],
		//"T":                [ IdTypePos(TypeReferenceKind.TemplateParameter) ],
		"ETint":            [ IdTypePos(TypeReferenceKind.Alias) ],
		"Enum":             [ IdTypePos(TypeReferenceKind.Enum) ],
		"En2":              [ IdTypePos(TypeReferenceKind.EnumValue) ],
		"En1":              [ IdTypePos(TypeReferenceKind.EnumValue),
		                      IdTypePos(TypeReferenceKind.Alias, 8, 9),
		                      IdTypePos(TypeReferenceKind.EnumValue, 8, 20) ],
		"T1":               [ IdTypePos(TypeReferenceKind.Alias) ],
		"size_t":           [ IdTypePos(TypeReferenceKind.Alias) ],
	];
	checkIdentifierTypes(m, exp2);

	source = q{
		int fun()
		{
			int sum;
			foreach(m; object.ModuleInfo)  // Line 5
				if (m) sum++;
			return sum;
		}
	};
	m = checkErrors(source, "");
	//dumpAST(m);
	checkTip(m,  6,  9, "(foreach variable) `object.ModuleInfo* m`");
	checkTip(m,  5, 12, "(foreach variable) `object.ModuleInfo* m`");
	checkTip(m,  5, 15, "(module) `object`\n...");
	checkTip(m,  5, 22, "(struct) `object.ModuleInfo`\n...");

	exp2 = [
		"fun":              [ IdTypePos(TypeReferenceKind.Function) ],
		"sum":              [ IdTypePos(TypeReferenceKind.LocalVariable) ],
		"m":                [ IdTypePos(TypeReferenceKind.ParameterVariable) ],
		"object":           [ IdTypePos(TypeReferenceKind.Module) ],
		"ModuleInfo":       [ IdTypePos(TypeReferenceKind.Struct) ],
	];
	checkIdentifierTypes(m, exp2);

	source = q{
		void fun()
		{
			string str = "hello";
			string cmd = ()     // Line 5
			{
				auto local = str.length;
				return str;
			}();
		}
	};
	m = checkErrors(source, "");
	//dumpAST(m);

	checkTip(m,  7, 10, "(local variable) `ulong local`");
	checkTip(m,  7, 18, "(local variable) `string str`");

	source = q{
		struct S(T)
		{
			T member;
		}                              // Line 5
		S!int x;
	};
	m = checkErrors(source, "");
	//dumpAST(m);

	checkTip(m,  6,  9, "(thread local global) `source.S!int source.x`");
	checkTip(m,  4,  6, "(field) `int source.S!int.member`");
	checkTip(m,  6,  3, "(struct) `source.S!int`");

	// scope statement in version caused crash
	source = q{
		void fun(uint p)
		{
			switch (p)
			{                            // Line 5
				case 1:
					version(all)
					{
						{
							int x = 4;   // Line 10
							int y = 3;
						}
					}
					else
					{
						{
							int y = 3;
						}
					}
					break;
				default:
			}
		}
	};
	m = checkErrors(source, "");
	//dumpAST(m);

	checkReferences(m,  10, 12, [TextPos(10, 12)]); // x

	exp2 = [
		"all": [IdTypePos(TypeReferenceKind.VersionIdentifier)],
		"p":   [IdTypePos(TypeReferenceKind.ParameterVariable)],
		"y":   [IdTypePos(TypeReferenceKind.LocalVariable)],
		"fun": [IdTypePos(TypeReferenceKind.Function)],
		"x":   [IdTypePos(TypeReferenceKind.LocalVariable)],
	];
	checkIdentifierTypes(m, exp2);

	// check for conditional not producing warning "unreachable code"
	source = q{
		void foo()
		{
			version(none)
			{                          // Line 5
			}
			int test;
		}
	};
	m = checkErrors(source, "");

	source = q{
		static if(__traits(compiles, () { Object o = new Object; })) {}
		static if(!__traits(compiles, () { auto o = Object; })) {}
	};
	m = checkErrors(source, "");

	checkTip(m,  2, 37, "(class) `object.Object`\n...");
	checkTip(m,  2, 44, "(local variable) `object.Object o`");
	checkTip(m,  3, 47, "(class) `object.Object`\n...");

	source = q{
		enum sz = __traits(classInstanceSize, Object);
	};
	m = checkErrors(source, "");

	checkTip(m,  2, 41, "(class) `object.Object`\n...");
	version(D_LP64)
		checkTip(m,  2, 8, "(constant) `ulong source.sz = 16LU`");

	// check for semantics in unittest
	source = q{
		unittest
		{
			int var1 = 1;
			int var2 = var1 + 1;       // Line 5
		}
	};
	m = checkErrors(source, "");
	checkTip(m,  5, 15, "(local variable) `int var1`");

	// check position of var in AddrExp
	source = q{
		void fun(int* p);
		void foo()
		{
			int var = 1;               // Line 5
			fun(&var);
		}
	};
	m = checkErrors(source, "");
	checkReferences(m, 5, 8, [TextPos(5,8), TextPos(6, 9)]); // var

	// check position of var in AddrExp
	source = q{
		struct S { int x = 3; }
		void fun(T)(T* p) {}
		void foo()
		{
			S var;               // Line 6
			fun!(S)(&var);
		}
	};
	m = checkErrors(source, "");

	checkTip(m,  7,  9, "(struct) `source.S`");

	// float properties
	opts.noDeprecated = false; // complex
	source = q{
		float flt;
		auto q = [flt.sizeof, flt.init, flt.epsilon, flt.mant_dig,
				  flt.infinity, flt.min_normal, flt.min_10_exp, flt.min_exp,
				  flt.max_10_exp, flt.max_exp]; // Line 5
		float fre(cfloat f)
		{
			return f.re + f.im;
		}
	};
	m = checkErrors(source, "");

	string nanF = select_by_version("", "nanF", "2.114", "float.nan");
	string infF = select_by_version("", "infF", "2.114", "float.infinity");
	checkTip(m,  3, 17, "(constant) `ulong float.sizeof = 4LU`");
	checkTip(m,  3, 29, "(constant) `float float.init = " ~ nanF ~ "`");
	checkTip(m,  3, 39, "(constant) `float float.epsilon = 1.19209e-07F`");
	checkTip(m,  3, 52, "(constant) `int float.mant_dig = 24`");
	checkTip(m,  4, 11, "(constant) `float float.infinity = " ~ infF ~ "`");
	checkTip(m,  4, 25, "(constant) `float float.min_normal = 1.17549e-38F`");
	checkTip(m,  4, 41, "(constant) `int float.min_10_exp = -37`");
	checkTip(m,  4, 57, "(constant) `int float.min_exp = -125`");
	checkTip(m,  5, 11, "(constant) `int float.max_10_exp = 38`");
	checkTip(m,  5, 27, "(constant) `int float.max_exp = 128`");
	checkTip(m,  8, 13, "(field) `float cfloat.re`");
	checkTip(m,  8, 20, "(field) `float cfloat.im`");

	opts.noDeprecated = true; // complex

	// check template arguments
	source = q{
		void fun(T)() {}
		void foo()
		{
			fun!(object.ModuleInfo)();  // Line 5
		}
	};
	m = checkErrors(source, "");

	checkTip(m,  5,  9, "(module) `object`\n...");
	checkTip(m,  5, 16, "(struct) `object.ModuleInfo`\n...");

	exp2 = [
		"fun":              [ IdTypePos(TypeReferenceKind.Function) ],
		"foo":              [ IdTypePos(TypeReferenceKind.Function) ],
		"object":           [ IdTypePos(TypeReferenceKind.Module) ],
		"ModuleInfo":       [ IdTypePos(TypeReferenceKind.Struct) ],
	];
	checkIdentifierTypes(m, exp2);

	// check template arguments
	source = q{
		template Templ(T)
		{
			struct S
			{                       // Line 5
				T payload;
			}
			enum value = 4;
		}
		void fun()                  // Line 10
		{
			Templ!(ModuleInfo).S arr;
			int v = Templ!Object.value;
		};
		struct Q { int q; }         // Line 15
		Templ!(Q).S tfun(Templ!(int).S s)
		{
			tmplfun!int(0);
			return typeof(return).init;
		}                           // Line 20
		void tmplfun(T)(T x){}
	};
	m = checkErrors(source, "");

	checkTip(m,  2, 12, "(template) `source.Templ(T)`");
	checkTip(m, 12,  4, "(template instance) `source.Templ!(object.ModuleInfo)`");
	checkTip(m, 12, 23, "(struct) `source.Templ!(object.ModuleInfo).S`");
	checkTip(m, 12, 11, "(struct) `object.ModuleInfo`\n...");
	checkTip(m, 13, 12, "(template instance) `source.Templ!(object.Object)`");
	checkTip(m, 13, 18, "(class) `object.Object`\n...");
	checkTip(m, 13, 25, "(constant) `int source.Templ!(object.Object).value = 4`");
	checkTip(m, 13, 25, "(constant) `int source.Templ!(object.Object).value = 4`");
	checkTip(m, 16, 15, "`source.Templ!(Q).S source.tfun(source.Templ!int.S s)`"); // todo: Q not fqn

	checkTip(m, 16, 15, "`#<source#source.d#>.#<Templ#source.d,2,12#>!(Q).#<S#source.d,4,11#> " ~
			 "#<source#source.d#>.#<tfun#source.d,16,15#>(#<source#source.d#>.#<Templ#source.d,2,12#>!int.#<S#source.d,4,11#> s)`", true);
	checkTip(m, 18,  4, "`void #<source#source.d#>.#<tmplfun#source.d,21,8#>!int(int x) pure nothrow @nogc @safe`", true);

	// check template arguments
	source = q{
		class Expression
		{
			int op;
		}                               // Line 5
		T ctfeEmplaceExp(T : Expression, Args...)(Args args)
		{
			return new T(args);
		}
		void fun(Expression e)          // Line 10
		{
			e = ctfeEmplaceExp!Expression();
		};
	};
	m = checkErrors(source, "");

	checkTip(m,  12, 17, "`source.Expression source.ctfeEmplaceExp!(source.Expression)() pure nothrow @safe`");
	checkTip(m,  12, 23, "(class) `source.Expression`");

	source = q{
		char[100] tempMem;
		size_t allocOffset = 0;

		char[] concat(char[] s, string a, string b) // Line 5
		{
			return s;
		}
		char[] tconcat(Args...)(Args args)
		{                                           // Line 10
			char[] r = concat(tempMem[allocOffset..$], args);
			return r;
		}
		void inst_tconcat()
		{
			auto t = tconcat("1", "2");
		}
	};
	m = checkErrors(source, "");
	checkTip(m,  11, 22, "(thread local global) `char[100] source.tempMem`");

	// check FQN types in cast
	source = q{
		void foo(Error*)
		{
			auto e = cast(object.Exception) null;
			auto p = cast(object.Exception*) null;  // Line 5
		}
	};
	m = checkErrors(source, "");
	//dumpAST(m);

	checkTip(m,  2, 12, "(class) `object.Error`\n...");
	checkTip(m,  4, 18, "(module) `object`\n...");
	checkTip(m,  4, 25, "(class) `object.Exception`\n...");
	checkTip(m,  5, 18, "(module) `object`\n...");
	checkTip(m,  5, 25, "(class) `object.Exception`\n...");

	exp2 = [
		"foo":       [ IdTypePos(TypeReferenceKind.Function) ],
		"object":    [ IdTypePos(TypeReferenceKind.Module) ],
		"Exception": [ IdTypePos(TypeReferenceKind.Class) ],
		"e":         [ IdTypePos(TypeReferenceKind.LocalVariable) ],
		"p":         [ IdTypePos(TypeReferenceKind.LocalVariable) ],
		"Error":     [ IdTypePos(TypeReferenceKind.Class) ],
	];
	checkIdentifierTypes(m, exp2);

	// fqn, function call on static members
	source = q{
		struct Mem
		{
			static Mem foo(int sz) { return Mem(); }
			ref Mem func(ref Mem m);             // Line 5
		}
		__gshared Mem mem;
		void fun()
		{
			source.Mem m = source.mem.foo(1234); // Line 10
		}
	};
	m = checkErrors(source, "");
	//dumpAST(m);

	checkTip(m,  5, 12, "`source.Mem source.Mem.func(ref source.Mem m) ref`"); // TDOO: ref after func?
	checkTip(m,  5,  8, "(struct) `source.Mem`");
	checkTip(m,  5, 21, "(struct) `source.Mem`");
	checkTip(m,  5, 25, "(parameter) `source.Mem m`");
	checkTip(m, 10, 30, "`source.Mem source.Mem.foo(int sz)`");
	checkTip(m, 10, 19, "(module) `source`");
	checkTip(m, 10, 26, "(__gshared global) `source.Mem source.mem`");
	checkTip(m, 10, 11, "(struct) `source.Mem`");
	checkTip(m, 10,  4, "(module) `source`");

	// UFCS
	source = q{
		int foo(Object o, int sz)
		{
			return sz * 2;
		}                            // Line 5
		int fun()
		{
			auto o = new Object;
			return o.    foo(4);
		}                            // Line 10
	};
	m = checkErrors(source, "");
	//dumpAST(m);

	checkTip(m,  9, 11, "(local variable) `object.Object o`");
	checkTip(m,  9, 17, "`int source.foo(object.Object o, int sz)`");

	// FQN
	source = q{
		module pkg.pkg2.mod; static import pkg.pkg2.mod;
		void goo()
		{
			import pkg.pkg2.mod : poo = goo;   // Line 5
			pkg.pkg2.mod.goo();
			poo();
			pkg.pkg2.mod.tmpl(1);
		}
		void tmpl(T)(T t) {}              // Line 10
	};
	m = checkErrors(source, "");

	checkTip(m,  6, 17, "`void pkg.pkg2.mod.goo()`");
	checkTip(m,  6, 13, "(module) `pkg.pkg2.mod`");
	checkTip(m,  6,  4, "(package) `pkg`");
	checkTip(m,  8,  4, "(package) `pkg`");
	checkTip(m,  8, 13, "(module) `pkg.pkg2.mod`");

	checkReferences(m,  6, 17, [TextPos(3,  8), TextPos(5, 32), TextPos(6, 17), TextPos(7,  4)]); // goo/poo
	checkReferences(m, 10,  8, [TextPos(8, 17), TextPos(10, 8)]); // tmpl
	checkReferences(m,  6, 13, [TextPos(2, 19), TextPos(2, 47), TextPos(5, 20), TextPos(6, 13), TextPos(8, 13)]); // mod
	checkReferences(m,  6,  4, [TextPos(2, 10), TextPos(2, 38), TextPos(5, 11), TextPos(6,  4), TextPos(8,  4)]); // pkg

	// UDA
	source = q{
		struct uda {}
		@uda int x;
		void foo(@uda uint u);
	};
	m = checkErrors(source, "");
	//dumpAST(m);

	checkTip(m,  3, 12, "(thread local global) `int source.x`");
	checkTip(m,  3,  4, "(struct) `source.uda`");
	checkTip(m,  4, 13, "(struct) `source.uda`");

	checkReferences(m, 2, 10, [TextPos(2, 10), TextPos(3, 4), TextPos(4, 13)]); // uda

	// member template function instance
	source = q{
		class ASTVisitor
		{
			void visitRecursive(T)(T node)
			{                                   // Line 5
			}
			void visitExpression(Node expr)
			{
				visitRecursive(expr);
			}                                  // Line 10
		}
		class Node {}
	};
	m = checkErrors(source, "");
	//dumpAST(m);
	checkTip(m,  9, 20, "(parameter) `source.Node expr`");
	checkTip(m,  9,  5, "`void source.ASTVisitor.visitRecursive!(source.Node)(source.Node node) pure nothrow @nogc @safe`");

	checkTip(m,  9,  5, "`void #<source#source.d#>.#<ASTVisitor#source.d,2,9#>.#<visitRecursive#source.d,4,9#>!" ~
			 "(#<source#source.d#>.#<Node#source.d,12,9#>)(#<source#source.d#>.#<Node#source.d,12,9#> node) pure nothrow @nogc @safe`", true);

	checkReferences(m, 9, 20, [TextPos(7, 30), TextPos(9, 20)]); // expr


	// deprecation
	source = q{
		deprecated void dep() {}
		void foo()
		{
			dep();
			source.dep();
		}
	};
	string decl_here = select_by_version("", "\n", "2.112", "\asource.d(2): `dep` is declared here\n");
	m = checkErrors(source,
					"5,3,5,4:Deprecation: function `source.dep` is deprecated" ~ decl_here ~
					"6,10,6,11:Deprecation: function `source.dep` is deprecated" ~ decl_here ~
					"6,10,6,11:Deprecation: function `source.dep` is deprecated" ~ decl_here);
	//dumpAST(m);

	// type references
	source = q{
		void foo(Object ss)
		{
			auto o = cast(Object)ss;
			auto s = S!Object(new Object);  // Line 5
		}
		struct S(T)
		{
			T payload;
		}
	};
	m = checkErrors(source, "");

	checkReferences(m, 2, 12, [TextPos(2,12), TextPos(4, 18), TextPos(5, 26), TextPos(5, 15)]); // Object

	// no semantics after error
	source = q{
		int abc;
		void funky()
		{
			a = 1
			if (a == 1)
			{
			}
		}
	};
	m = checkErrors(source,
		"6,3,6,4:Error: found `if` when expecting `;` following expression\a" ~
			"source.d(5): expression: `a = 1`\n" ~
		"6,9,6,10:Error: found `==` when expecting `)`\n" ~
		"6,12,6,13:Error: missing `{ ... }` for function literal\n" ~
		"6,12,6,13:Error: found `1` when expecting `;` following expression\a" ~
			"source.d(6): expression: ``\n" ~
		"6,13,6,14:Error: found `)` instead of statement\n" ~
		"9,2,9,3:Error: unmatched closing brace\n" ~
		"5,3,5,4:Error: undefined identifier `a`\n" ~
		"6,7,6,8:Error: undefined identifier `a`\n");

	exp2 = [
		"abc":             [ IdTypePos(TypeReferenceKind.TLSVariable) ],
		"funky":           [ IdTypePos(TypeReferenceKind.Function) ],
	];
	checkIdentifierTypes(m, exp2);

	///////////////////////////////////////////////////////////
	// check array initializer
	filename = "tok.d";
	source = q{
		module tok;
		enum TOK : ubyte
		{
			reserved,

			// Other
			leftParentheses,
			rightParentheses,
			max_
		}
		enum PREC : int
		{
			zero,
			expr,
		}
	};
	m = checkErrors(source, "");
	source = q{
		import tok;
		immutable PREC[TOK.max_] precedence =
		[
			TOK.reserved : PREC.zero,             // Line 5
			TOK.leftParentheses : PREC.expr,
		];
	};
	filename = "source.d";
	m = checkErrors(source, "");

	// TODO: checkTip(m, 3, 18, "(enum) `tok.TOK`");
	checkTip(m, 3, 22, "(enum value) `tok.TOK.max_ = 3`");
	checkTip(m, 3, 13, "(enum) `tok.PREC`");
	checkTip(m, 5,  4, "(enum) `tok.TOK`");
	checkTip(m, 5,  8, "(enum value) `tok.TOK.reserved = cast(ubyte)0u`");
	checkTip(m, 5, 19, "(enum) `tok.PREC`");
	checkTip(m, 5, 24, "(enum value) `tok.PREC.zero = 0`");

	IdTypePos[][string] exp4 = [
		"tok":             [ IdTypePos(TypeReferenceKind.Package) ],
		"zero":            [ IdTypePos(TypeReferenceKind.EnumValue) ],
		"expr":            [ IdTypePos(TypeReferenceKind.EnumValue) ],
		"reserved":        [ IdTypePos(TypeReferenceKind.EnumValue) ],
		"leftParentheses": [ IdTypePos(TypeReferenceKind.EnumValue) ],
		"max_":            [ IdTypePos(TypeReferenceKind.EnumValue) ],
		"PREC":            [ IdTypePos(TypeReferenceKind.Enum) ],
		"TOK":             [ IdTypePos(TypeReferenceKind.Enum) ],
		"precedence":      [ IdTypePos(TypeReferenceKind.GSharedVariable) ],
	];
	checkIdentifierTypes(m, exp4);

	source = q{
		int[] darr = [ TypeInfo_Class.ClassFlags.isCOMclass ];
		int[int] aarr =
		[
			TypeInfo_Class.ClassFlags.isCOMclass : 1,  // Line 5
			1 : TypeInfo_Class.ClassFlags.isCOMclass
		];
		int[] iarr = [ TypeInfo_Class.ClassFlags.noPointers : 1 ];
		void fun()
		{                                              // Line 10
			auto a = darr.length + aarr.length;
			auto p = darr.ptr;
		}
	};
	m = checkErrors(source, "");
	checkTip(m,  2, 18, "(class) `object.TypeInfo_Class`\n...");
	checkTip(m,  2, 33, "(enum) `object.TypeInfo_Class.ClassFlags`");
	checkTip(m,  2, 44, "(enum value) `object.TypeInfo_Class.ClassFlags.isCOMclass = cast(ushort)1u`");
	checkTip(m,  5, 4, "(class) `object.TypeInfo_Class`\n...");
	checkTip(m,  5, 19, "(enum) `object.TypeInfo_Class.ClassFlags`");
	checkTip(m,  5, 30, "(enum value) `object.TypeInfo_Class.ClassFlags.isCOMclass = cast(ushort)1u`");
	checkTip(m,  6, 8, "(class) `object.TypeInfo_Class`\n...");
	checkTip(m,  6, 23, "(enum) `object.TypeInfo_Class.ClassFlags`");
	checkTip(m,  6, 34, "(enum value) `object.TypeInfo_Class.ClassFlags.isCOMclass = cast(ushort)1u`");
	checkTip(m,  8, 18, "(class) `object.TypeInfo_Class`\n...");
	checkTip(m,  8, 33, "(enum) `object.TypeInfo_Class.ClassFlags`");
	checkTip(m,  8, 44, "(enum value) `object.TypeInfo_Class.ClassFlags.noPointers = cast(ushort)2u`");
	checkTip(m, 11, 18, "(field) `ulong int[].length`");
	checkTip(m, 11, 32, "(field) `ulong int[int].length`");
	checkTip(m, 12, 18, "(field) `int* int[].ptr`");

	checkReferences(m, 2, 44, [TextPos(2,44), TextPos(5, 30), TextPos(6, 34)]); // isCOMclass

	IdTypePos[][string] exp3 = [
		"isCOMclass":       [ IdTypePos(TypeReferenceKind.EnumValue) ],
		"noPointers":       [ IdTypePos(TypeReferenceKind.EnumValue) ],
		"TypeInfo_Class":   [ IdTypePos(TypeReferenceKind.Class) ],
		"ClassFlags":       [ IdTypePos(TypeReferenceKind.Enum) ],
		"darr":             [ IdTypePos(TypeReferenceKind.TLSVariable) ],
		"aarr":             [ IdTypePos(TypeReferenceKind.TLSVariable) ],
		"iarr":             [ IdTypePos(TypeReferenceKind.TLSVariable) ],
		"fun":              [ IdTypePos(TypeReferenceKind.Function) ],
		"length":           [ IdTypePos(TypeReferenceKind.MemberVariable) ],
		"ptr":              [ IdTypePos(TypeReferenceKind.MemberVariable) ],
		"a":                [ IdTypePos(TypeReferenceKind.LocalVariable) ],
		"p":                [ IdTypePos(TypeReferenceKind.LocalVariable) ],
	];
	checkIdentifierTypes(m, exp3);

	// more than 7 cases translated to table
	source = q{
		bool isReserved(const(char)[] ident)
		{
			// more than 7 cases use dup
			switch (ident)
			{
				case "DigitalMars":
				case "GNU":
				case "LDC":
				case "SDC":
				case "Windows":
				case "Win32":
				case "Win64":
				case "linux":
				case "OSX":
				case "iOS":
				case "TVOS":
				case "WatchOS":
				case "FreeBSD":
				case "OpenBSD":
				case "NetBSD":
				case "DragonFlyBSD":
				case "BSD":
				case "Solaris":
					return true;
				default:
					return false;
			}
		}
	};
	m = checkErrors(source, "");

	// change settings to restart everything
	opts.unittestOn = false;
	filename = "source2.d";
	m = checkErrors(source, "");

	// can object.d create reserved classes, e.g. Error?
	source = q{
		module object;
		alias ulong size_t;
		class Object
		{
		}
		class Throwable
		{
		}
		class Error : Throwable
		{
		}
	};
	m = checkErrors(source, "");
	// beware: bad object.d after this point
	lastContext = null;

	///////////////////////////////////////////////////////////
	// check imports, selective and renamed
	filename = "shell.d";
	source = q{
		module shell;
		alias uint VSITEMID;
		const VSITEMID VSITEMID_NIL = cast(VSITEMID)(-1);
		struct shell_struct {}
		class original {}
		void tmplFun(T)(T t) {}
	};
	m = checkErrors(source, "");
	source = q{
		import shell : VSITEMID_NIL, shell_struct, renamed = original, tmplFun;
		void ffoo()
		{
			if (uint(1) == VSITEMID_NIL) {} // Line 5
		}
		shell_struct s;
		renamed r;
	};
	filename = "source.d";
	m = checkErrors(source, "");

	checkTip(m, 5, 19, "(constant global) `const(uint) shell.VSITEMID_NIL`");
	checkDefinition(m, 5, 19, "shell.d", 4, 18); // VSITEMID_NIL
	checkDefinition(m, 7, 3, "shell.d", 5, 10); // shell_struct
	checkTip(m, 7, 3, "(struct) `shell.shell_struct`");
	checkTip(m, 8, 3, "(alias) `source.renamed = shell.original`");
	checkDefinition(m, 2, 38, "shell.d", 5, 10); // shell_struct in import
	checkDefinition(m, 2, 56, "shell.d", 6, 9); // original in import
	checkDefinition(m, 2, 66, "shell.d", 7, 8); // tmplFun in import
	checkDefinition(m, 8, 3, "shell.d", 6, 9); // renamed

	IdTypePos[][string] exp5 = [
		"shell":         [ IdTypePos(TypeReferenceKind.Module) ],
		"VSITEMID_NIL":  [ IdTypePos(TypeReferenceKind.GSharedVariable) ],
		"shell_struct":  [ IdTypePos(TypeReferenceKind.Struct) ],
		"ffoo":          [ IdTypePos(TypeReferenceKind.Function) ],
		"s":             [ IdTypePos(TypeReferenceKind.TLSVariable) ],
		"r":             [ IdTypePos(TypeReferenceKind.TLSVariable) ],
		"original":      [ IdTypePos(TypeReferenceKind.Class) ],
		"renamed":       [ IdTypePos(TypeReferenceKind.Alias) ],
		"tmplFun":       [ IdTypePos(TypeReferenceKind.Template) ],
	];
	checkIdentifierTypes(m, exp5);

	///////////////////////////////////////////////////////////
	// parameter storage class
	lastContext = null;
	filename = "source.d";
	source = q{
		void funIn(in int p) {}
		void funRef(ref int p) {}
		void funOut(out int p) {}
		void funLazy(lazy int p) {}  // Line 5

		void foo(int[] arr)
		{
			int x;
			funIn(x);                // Line 10
			funRef(x);
			funOut(x);
			funLazy(x);
			funRef(arr[3]);
		}
	};
	m = checkErrors(source, "");

	auto stcpos = findParameterStorageClass(m);
	assert_equal(stcpos.length, 4);
	assert_equal(stcpos[0], ParameterStorageClassPos(0, 11, 11));
	assert_equal(stcpos[1], ParameterStorageClassPos(1, 12, 11));
	assert_equal(stcpos[2], ParameterStorageClassPos(2, 13, 12));
	assert_equal(stcpos[3], ParameterStorageClassPos(0, 14, 11));

	// extracted from regex.d, caused an assertion in dinterpret.d
	//  because the type must not be saved to TemplateValueParameter.specValue
	source = q{
		enum IR { End }
		static op(int code:IR.End)() {}

		void foo() 
		{
			op!(0);
		}
	};
	m = checkErrors(source, "");

	///////////////////////////////////////////////////////////
	// check array initializer
	auto tmpl_source = q{
		T func(T)(T x)
		{
			return x;    // Line 4
		}
		T func2(T)(T x)
		{
			return x;    // Line 8
		}
	};
	filename = "source.d";
	auto tmpl_m = checkErrors(tmpl_source, "");
	source = q{
		import source;
		int foo()
		{
			return func(3);
		}
	};
	filename = "invoke.d";
	m = checkErrors(source, "");

	checkTip(tmpl_m, 4, 11, "(parameter) `int x`");
	filename = "source.d";

	version(all) //ReinitSemanticAll)
	{
		// parsing the template source file again forgets all instantiations
		tmpl_m = checkErrors(tmpl_source, "");
		analyzeInvalidatedModule(false);
		checkTip(tmpl_m, 4, 11, "(parameter) `int x`");
		//checkTip(tmpl_m, 8, 11, "(parameter) `T x`");
	}

	source = q{
		template Templ(T, int n)
		{
			struct Templ
			{
				T[n] payload;
			}
		}
		version(VisualDServer) private Templ!(int, 3) _example;
	};
	m = checkErrors(source, "");

	checkTip(m, 6, 10, "(field) `int[3] source.Templ!(int, 3).payload`");

	m = null;
}

unittest
{
	string filename = "source.d";
	string source;

	Module checkOutline(string src, int depth, string[] expected)
	{
		initErrorMessages(filename);
		Module parsedModule = createModuleFromText(filename, src);
		assert(parsedModule);

		string[] lines = getModuleOutline(parsedModule, depth);
		assert_equal(lines.length, expected.length);
		for (size_t i = 0; i < lines.length; i++)
			assert_equal(lines[i], expected[i]);
		return parsedModule;
	}

	source =
	q{                                   // Line 1
		struct S
		{
			int field1 = 3;
			static long stat1 = 7;       // Line 5
			int fun(int par) { return field1 + par; }
		}
		void foo()
		{
			S anS;                       // Line 10
			int x = anS.fun(1);
		}
		int fun(S s)
		{
			class Nested                 // Line 15
			{
				override string toString() { return "nested"; }
				void method() {}
				struct Inner
				{                        // Line 20
					void test();
				}
			}
			return 7;
		}                                // Line 25
		template tmpl(T)
		{
			struct helper { T x; }
			class tmpl { helper* hlp; }
			enum E { E1, E2 }            // Line 30
		}
		auto tmplfun(T)(T x) { return x; }
		enum { anonymous }
	};

	string[] expected =
	[
		"1:2:7:STRU:S",
		"2:6:6:FUNC:fun(int par)",
		"1:8:12:FUNC:foo()",
		"1:13:25:FUNC:fun(S s)",
		"2:15:23:CLSS:Nested",
		"3:17:17:FUNC:toString()",
		"3:18:18:FUNC:method()",
		"3:19:22:STRU:Inner",
		// "4:21:FUNC:test()",
		"1:26:31:TMPL:tmpl(T)",
		"2:28:28:STRU:helper",
		"2:29:29:CLSS:tmpl",
		"2:30:30:ENUM:E",
		"1:32:32:FUNC:tmplfun(T x)",
	];
	checkOutline(source, 3, expected);
}

void writeGCStats()
{
	import core.memory;
	import std.stdio;
	auto stats = GC.stats;
	writeln("GC: ", stats.usedSize >> 20, " MB used, ", stats.freeSize >> 20, " MB free");
}

void check_leaks()
{
	import core.memory;

	version(none)
	{
		//mModules = null;
		lastContext = null;
		Module.loadModuleHandler = null;
		dmdInit();
		dmdReinit();
	}
	else
		reinitSemanticModules();

	version(traceGC)
		wipeStack();
	GC.collect();

	writeGCStats();
	version(traceGC)
		dumpGC();
}

void test_ana_dmd()
{
	import core.memory;
	import std.path;
	import std.file;

	dmdInit();

	string thisdir = std.path.dirName(__FILE_FULL_PATH__);
	string srcdir = std.path.buildPath(thisdir, "dmd", "compiler", "src");

	Options opts;
	opts.predefineDefaultVersions = true;
	opts.x64 = true;
	opts.msvcrt = true;
	opts.warnings = true;
	opts.importDirs = guessImportPaths() ~ srcdir ~ dirName(dirName(thisdir));
	opts.stringImportDirs ~= srcdir ~ "/dmd/res"; // for default_ddoc_theme.ddoc 
	opts.stringImportDirs ~= srcdir ~ "/../.."; // for VERSION
	opts.versionIds ~= "MARS";
	//opts.versionIds ~= "NoBackend";

	auto filename = std.path.buildPath(srcdir, "dmd", "expressionsem.d");

	Module checkErrors(string src, string expected_err)
	{
		try
		{
			initErrorMessages(filename);
			Module parsedModule = createModuleFromText(filename, src);
			assert(parsedModule);
			Module m = analyzeModule(parsedModule, opts);
			auto err = getErrorMessages();
			auto other = getErrorMessages(true);
			if (expected_err != "<ignore>")
			{
				assert_equal(err, expected_err);
				assert_equal(other, "");
			}
			return m;
		}
		catch(Throwable t)
		{
			throw t;
		}
	}

	version(none)
	{
	version(traceGC)
	{
		import core.memory;
		GC.collect();
		writeGCstats();
		dumpGC();
	}

	void test_file(string srcfile)
	{
		string src = cast(string)std.file.read(srcfile);
		filename = srcfile;
		Module m = checkErrors(src, "");
	}
	test_file(std.path.buildPath(srcdir, r"..\test\runnable\testaa2.d"));
	}

	void test_sem()
	{
		bool dump = false;
		string source;
		Module m;
		int i = 0;
		//foreach(i; 0..40)
		{
			filename = __FILE_FULL_PATH__;
			source = cast(string)std.file.read(filename);
			if (!hasPhobos || i & 1)
			{
				import std.array;
				source = replace(source, "std", "stdx");
				m = checkErrors(source, "<ignore>");
			}
			else
				m = checkErrors(source, "");

			m = null;
			version(no_traceGC)
			{
				check_leaks();
			}
			else
			{
				if ((i % 4) == 0)
					check_leaks();
					// GC.collect();
				writeGCStats();
			}
		}

		foreach(f; ["expressionsem.d", "typesem.d", "statementsem.d"])
		{
			filename = std.path.buildPath(srcdir, "dmd", f);
			source = cast(string)std.file.read(filename);
			m = checkErrors(source, "");

			version(traceGC)
			{
				GC.collect();
				writeGCStats();
			}
		}
	}
	test_sem();

	void test_leaks()
	{
		bool dump = false;
		string source;
		Module m;

		foreach(f; ["access.d", "aggregate.d", "aliasthis.d", "argtypes_sysv_x64.d", "arrayop.d"])
		{
			filename = std.path.buildPath(srcdir, "dmd", f);
			source = cast(string)std.file.read(filename);
			m = checkErrors(source, "");

			version(traceGC)
			{
				//GC.collect();
				auto stats = GC.stats;
				writeGCStats();
				if (stats.usedSize > 200_000_000)
				{
					m = null;
					check_leaks();
					auto nstats = GC.stats();
					import core.stdc.stdio;
					printf("reinit: stats.usedSize %zd -> %zd\n", stats.usedSize, nstats.usedSize);
				}
			}
		}
		version(traceGC)
			writeGCStats();
	}
	test_leaks();

	void test_std()
	{
		filename = "re.d";
		bool dump = false;
		string source = q{
			import std;
			void main() {
				auto re = regex(`([0-9]+)\.([0-9]+)(\.([0-9]+))?([-\.]?([abr])?[a-z]*[-\.]?([0-9]*))?`);
			}
		};
		Module m = checkErrors(source, "");
	}
	if (hasPhobos)
		test_std();
}

unittest
{
	test_ana_dmd();
}

//version = test;
version(test):

// https://issues.dlang.org/show_bug.cgi?id=20253
enum TTT = 9;
void dummy()
{
	import std.file;
	std.file.read(""); // no tip on std and file
	auto x = TTT;
	int[] arr;
	auto s = arr.ptr;
	auto y = arr.length;
	enum my = arr.mangleof;
	enum zi = size_t.init;
	enum z0 = size_t.min;
	enum z1 = size_t.max;
	enum z2 = size_t.alignof;
	enum z3 = size_t.stringof;
	enum z4 = size_t.mangleof;
	cfloat flt = cfloat.nan;
	auto q = [cast(cfloat)flt.sizeof, flt.init, flt.epsilon, flt.mant_dig, flt.infinity,
			  flt.re, flt.im, flt.min_normal, flt.min_10_exp];
	//auto ti = Object.classinfo;
}

struct XMem
{
	int x;
	void foo2(int xx = TTT + 1);
	static XMem foo(int sz) { return XMem(); }
}
__gshared XMem xmem;
auto foo3(ref XMem x, @uda(EE) int sz)
{
	XMem m;
	m.x = 3;
	fun!XMem(x);
	return x;
}

template Templ(T, int n)
{
	struct Templ
	{
		T payload;
	}
}
version(VisualDServer) { struct T {}
		Templ!(T, 3) a;
}

import vdc.dmdserver.dmdinit;

void fun(T)(T p) if(TTT == 9)
{
	Templ!(XMem, TTT) arr;
	vdc.dmdserver.semanalysis.XMem m1 = vdc.dmdserver.semanalysis.xmem.foo(1234);
	vdc.dmdserver.semanalysis.XMem m2 = vdc.dmdserver.semanalysis.xmem.foo(1234);
	Enum* ee;
}
void goo()
{
	import std.file; 
	XMem m;
	vdc.dmdserver.semanalysis.foo3(m, 1234);
	std.file.read("abc");
}
enum Enum
{
	En1, En2, En3
}

alias En1 = Enum.En1;
enum EE = Enum.En2;
alias object.Object E1;
alias E2 = EE;
alias E3 = E2;
alias ET(T) = T.sizeof;   // Line 5
enum msg = "huhu";

@nogc:
struct uda { int x; string y; }
@EE @uda(EE, msg) shared int x;

import core.memory;
static assert(__traits(compiles, () { Enum ee = En1; }));
static assert(!__traits(compiles, () { Enum ee = En; }));

int abc;

void funky()
{
	int a = 1;
	if (a == 1)
	{
	}
}
