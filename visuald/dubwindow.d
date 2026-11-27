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
import visuald.dimagelist;
import visuald.register;
import visuald.hierutil;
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
import std.process : execute, ExecConfig = Config;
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
	bool   declared;    // listed in the manifest of the project
	bool   active;      // used by the current configuration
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

// The dub executable matching the compiler the project is built with, mirroring the
// resolution done by msbuild\dub.targets
string getDubExe(string projfile)
{
	GlobalOptions opt = Package.GetGlobalOptions();

	// an executable configured in Tools > Options takes precedence
	if(opt.dubPath.length && std.file.exists(opt.dubPath))
		return opt.dubPath;

	string ldcdub = normalizeDir(opt.LDC.InstallDir) ~ "bin\\dub.exe";
	string dmddub = normalizeDir(opt.DMD.InstallDir) ~ "windows\\bin\\dub.exe";
	string compiler = getProjectDCompiler(projfile);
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

DubResult runDub(string dubexe, string workdir, string[] args)
{
	DubResult res;
	res.status = -1;
	try
	{
		auto pr = execute([dubexe] ~ args, null, ExecConfig.suppressConsole, size_t.max, workdir);
		res.status = pr.status;
		res.output = pr.output;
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

	sort!((ref a, ref b) => a.name < b.name)(pkgs);
	return pkgs;
}

DubPackage[] readJsonDependencies(string text)
{
	DubPackage[] pkgs;
	JSONValue root;
	try
		root = parseJSON(text);
	catch(Exception e)
		return pkgs;

	auto deps = jsonMember(&root, "dependencies");
	if(!deps)
		return pkgs;

	void addPackage(string name, JSONValue* spec)
	{
		if(!name.length)
			return;
		DubPackage pkg;
		pkg.name = name;
		pkg.declared = true;
		if(spec)
		{
			if(spec.type == JSONType.string)
				pkg.requested = spec.str;
			else if(spec.type == JSONType.object)
			{
				pkg.requested = jsonString(spec, "version");
				pkg.path = jsonString(spec, "path");
			}
		}
		pkgs ~= pkg;
	}

	switch(deps.type)
	{
		case JSONType.object:
			foreach(name, ref spec; deps.object)
				addPackage(name, &spec);
			break;
		case JSONType.string:
			addPackage(deps.str, null);
			break;
		case JSONType.array:
			foreach(ref spec; deps.array)
				if(spec.type == JSONType.string)
					addPackage(spec.str, null);
			break;
		default:
			break;
	}
	return pkgs;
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

// The packages of the resolved dependency graph, from "dub describe"
DubPackage[] readDubDescribe(DubResult res)
{
	DubPackage[] pkgs;
	if(!res.ok())
		return pkgs;

	JSONValue root;
	try
		root = parseJSON(res.output);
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
		while(i < text.length && (text[i] == ' ' || text[i] == '\t' || text[i] == '\r' || text[i] == '\n'))
			i++;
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

	Window _wndParent;
	DubWindowBack _wndBack;
	HFONT mDlgFont;
	int fWidth, fHeight;
	int mTextHeight, mTextWidth;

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

	extern(D) void _OnParentResize(){}

	void _CheckSize()
	{
		if (!_wndParent || !_wndBack)
			return;
		RECT rc;
		_wndParent.GetClientRect(&rc);
		int w = rc.right - rc.left;
		int h = rc.bottom - rc.top;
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
		foreach (i, col; ["Package", "Requested", "Resolved", "Description"])
		{
			LVCOLUMNW colw;
			colw.mask = LVCF_FMT | LVCF_TEXT | LVCF_WIDTH;
			colw.fmt = LVCFMT_LEFT;
			colw.cx = 100;
			colw.pszText = cast(wchar*)toUTF16z(col);
			SendMessageW(_wndList.hwnd, LVM_INSERTCOLUMNW, i, cast(LPARAM)&colw);
		}

		_wndShowAll = new CheckBox(_wndBack, "Show all packages", IDC_DUB_SHOWALL);
		_wndStatus = new Label(_wndBack, "", 0);

		_wndBack.applyTheme();

		RECT r;
		_wndBack.GetClientRect(&r);
		_layoutViews(r.right - r.left, r.bottom - r.top);

		refreshProjects();
		return 1;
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
		_wndProject.setRect(x + labelw + gap, y, right - (x + labelw + gap), edh);
		y += btnh + gap;

		_wndPackageLabel.setRect(x, y + (btnh - lh) / 2, labelw, lh);
		int addx = right - btnw;
		int remx = addx - btnw - gap;
		_wndPackage.setRect(x + labelw + gap, y, remx - gap - (x + labelw + gap), edh);
		_wndAdd.setRect(addx, y, btnw, btnh);
		_wndRemove.setRect(remx, y, btnw, btnh);
		y += btnh + gap;

		_wndSearchLabel.setRect(x, y + (btnh - lh) / 2, labelw, lh);
		int refreshx = right - btnw;
		int upgx = refreshx - btnw - gap;
		int searx = upgx - btnw - gap;
		_wndSearch.setRect(x + labelw + gap, y, searx - gap - (x + labelw + gap), edh);
		_wndSearchButton.setRect(searx, y, btnw, btnh);
		_wndUpgrade.setRect(upgx, y, btnw, btnh);
		_wndRefresh.setRect(refreshx, y, btnw, btnh);
		y += btnh + gap;

		int bottomy = h - m - btnh;
		_wndShowAll.setRect(x, bottomy, mTextWidth * 22, btnh);
		int statusx = x + mTextWidth * 22 + gap;
		_wndStatus.setRect(statusx, bottomy + (btnh - lh) / 2, right - statusx, lh);

		int listy = y;
		int listh = bottomy - gap - listy;
		if (listh < mTextHeight * 3)
			return;
		_wndList.setRect(x, listy, right - x, listh);

		// The columns follow the width of the window
		int listw = right - x;
		_setColumnWidth(0, listw * 26 / 100);
		_setColumnWidth(1, listw * 14 / 100);
		_setColumnWidth(2, listw * 14 / 100);
		_setColumnWidth(3, listw - listw * 54 / 100);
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
		loadPackages();
	}

	void loadPackages()
	{
		if (!_wndList)
			return;

		_searchHits = null;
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
			if (auto v = dep.name in selections)
				dep.resolved = *v;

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
					_packages ~= pkg;
				}
			}

			if (!deps.length)
				setStatus("The manifest of the project has no dependencies.");
			else
				setStatus(format("%d dependencies, %d packages in the dependency graph.", deps.length, all.length));
		}

		_packages = deps ~ _packages;
		showPackages();
	}

	// The rows currently shown in the list
	DubPackage[] _rows;
	DubPackage[] _searchHits;

	void showPackages()
	{
		if (!_wndList)
			return;

		_wndList.SendMessage(LVM_DELETEALLITEMS);

		DubPackage[] rows;
		if (_searchHits.length)
			rows = _searchHits;
		else
			foreach (pkg; _packages)
				if (_showAll || pkg.declared || pkg.active)
					rows ~= pkg;

		foreach (i, pkg; rows)
		{
			LVITEM lvi;
			lvi.mask = LVIF_TEXT;
			lvi.iItem = cast(int)i;
			lvi.iSubItem = 0;
			lvi.pszText = _toUTF16z(pkg.name);
			_wndList.SendItemMessage(LVM_INSERTITEM, lvi);

			_setSubItem(i, 1, pkg.requested);
			_setSubItem(i, 2, pkg.resolved);
			_setSubItem(i, 3, pkg.description);
		}
		_rows = rows;

		if (_wndRemove)
			_wndRemove.setEnabled(false);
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
		if (_wndRemove)
			_wndRemove.setEnabled(selectedPackage().declared);
	}

	/////////////////////////////////////////////////////////////////////////////////
	// The commands of the window

	void _onRefresh()
	{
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

		setStatus(format("Adding %s ...", name));
		DubResult res = runDub(_dubExe, dirName(_manifest), ["add", name, "--non-interactive"]);
		if (!res.ok())
			setStatus(format("dub add %s failed: %s", name, dubErrorMessage(res)));
		else
		{
			_wndPackage.setText("");
			_searchHits = null;
			setStatus(format("Added %s to %s.", name, baseName(_manifest)));
			loadPackages();
		}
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
		if (!term.length)
		{
			setStatus("Enter a term to search the package registry for.");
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
		{
			_searchHits = readDubSearch(res);
			setStatus(format("%d packages found for %s.", _searchHits.length, term));
		}
		showPackages();
	}

	void _onUpgrade()
	{
		if (!_manifest.length)
		{
			setStatus("The project has no dub.json or dub.sdl to upgrade.");
			return;
		}

		setStatus("Upgrading dependencies ...");
		DubResult res = runDub(_dubExe, dirName(_manifest), ["upgrade", "--non-interactive"]);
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

// Whether any project of the solution uses dub
bool solutionHasDubManifest()
{
	foreach (prj; enumDubProjects())
		if (prj.manifest.length)
			return true;
	return false;
}
