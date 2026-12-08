// This file is part of Visual D
//
// Visual D integrates the D programming language into Visual Studio
// Copyright (c) 2010 by Rainer Schuetze, All Rights Reserved
//
// Distributed under the Boost Software License, Version 1.0.
// See accompanying file LICENSE.txt or copy at http://www.boost.org/LICENSE_1_0.txt

module visuald.dpackage;

import visuald.windows;
import core.stdc.stdlib;
import std.windows.charset;
import std.string;
import std.utf;
import std.path;
import std.file;
import std.conv;
import std.array;
import std.exception;
import std.algorithm;
import std.datetime;
import std.process : execute, ExecConfig = Config;
static import std.ascii;

import stdext.path;
import stdext.array;
import stdext.file;
import stdext.string;
import stdext.registry;

import visuald.comutil;
import visuald.disasm;
import visuald.hierutil;
import visuald.hierarchy;
import visuald.stringutil;
import visuald.fileutil;
import visuald.dproject;
import visuald.automation;
import visuald.build;
import visuald.config;
import visuald.ctfedebug;
import visuald.chiernode;
import visuald.dlangsvc;
import visuald.dimagelist;
import visuald.logutil;
import visuald.propertypage;
import visuald.winctrl;
import visuald.register;
import visuald.intellisense;
import visuald.searchsymbol;
import visuald.tokenreplacedialog;
import visuald.cppwizard;
import visuald.dubwindow;
import visuald.profiler;
import visuald.library;
import visuald.pkgutil;
import visuald.colorizer;
import visuald.taskprovider;
import visuald.updates;
import visuald.vdserverclient;
import xml = visuald.xmlwrap;

import sdk.win32.winreg;
import sdk.win32.oleauto;

import sdk.vsi.vsshell;
import sdk.vsi.vssplash;
import sdk.vsi.proffserv;
import sdk.vsi.vsshell90;
import sdk.vsi.vsshell110; // for IVsUIShell5
import sdk.vsi.objext;
static import dte = sdk.vsi.dte80a;
static import dte2 = sdk.vsi.dte80;

///////////////////////////////////////////////////////////////////////

struct LanguageProperty
{
	wstring name;
	DWORD value;
}

const string pkg_version  = extractDefine(import("version"), "VERSION_MAJOR") ~ "." ~
                            extractDefine(import("version"), "VERSION_MINOR");
const string plk_version  = "0.3"; // for VS2008 or earlier
const string bld_version  = extractDefine(import("version"), "VERSION_BUILD");
const string beta_version = extractDefine(import("version"), "VERSION_BETA");
const string full_version = pkg_version  ~ "." ~
                            extractDefine(import("version"), "VERSION_REVISION") ~
                            (bld_version != "0" ? beta_version ~ bld_version : "");

/*---------------------------------------------------------
 * Globals
 *---------------------------------------------------------*/
const wstring g_languageName             = "D"w;
const wstring g_packageName              = "Visual D"w;
const  string g_packageVersion           = pkg_version;
const wstring g_packageCompany           = "Rainer Schuetze"w;
const wstring[] g_languageFileExtensions = [ ".d"w, ".di"w, ".mixin"w ];
const wstring g_defaultProjectFileExtension = "visualdproj"w;
const wstring[] g_projectFileExtensions  = [ "visualdproj"w, "dproj"w ];

// CLSID registered in extensibility center (PLK)
const GUID    g_packageCLSID             = uuid("002a2de9-8bb6-484d-987f-7e4ad4084715");
const GUID    g_vendorCLSID              = uuid("002a2de9-8bb6-484d-987e-7e4ad4084715");

const GUID    g_languageCLSID            = uuid("002a2de9-8bb6-484d-9800-7e4ad4084715");
const GUID    g_projectFactoryCLSID      = uuid("002a2de9-8bb6-484d-9802-7e4ad4084715");
const GUID    g_intellisenseCLSID        = uuid("002a2de9-8bb6-484d-9801-7e4ad4084715");
const GUID    g_commandSetCLSID          = uuid("002a2de9-8bb6-484d-9803-7e4ad4084715");
const GUID    g_searchWinCLSID           = uuid("002a2de9-8bb6-484d-9804-7e4ad4084715");
const GUID    g_debuggerLanguage         = uuid("002a2de9-8bb6-484d-9805-7e4ad4084715");
const GUID    g_expressionEvaluator      = uuid("002a2de9-8bb6-484d-9806-7e4ad4084715");
const GUID    g_profileWinCLSID          = uuid("002a2de9-8bb6-484d-9807-7e4ad4084715");
const GUID    g_tokenReplaceWinCLSID     = uuid("002a2de9-8bb6-484d-9808-7e4ad4084715");
const GUID    g_outputPaneCLSID          = uuid("002a2de9-8bb6-484d-9809-7e4ad4084715");
const GUID    g_CppWizardWinCLSID        = uuid("002a2de9-8bb6-484d-980a-7e4ad4084715");
const GUID    g_DisasmWinCLSID           = uuid("002a2de9-8bb6-484d-9830-7e4ad4084715");
const GUID    g_dubWinCLSID              = uuid("002a2de9-8bb6-484d-9831-7e4ad4084715");

const GUID    g_omLibraryManagerCLSID    = uuid("002a2de9-8bb6-484d-980b-7e4ad4084715");
const GUID    g_omLibraryCLSID           = uuid("002a2de9-8bb6-484d-980c-7e4ad4084715");
const GUID    g_ProjectItemWizardCLSID   = uuid("002a2de9-8bb6-484d-980d-7e4ad4084715");

const GUID    g_unmarshalEnumOutCLSID    = uuid("002a2de9-8bb6-484d-980e-7e4ad4084715");
// const GUID g_unmarshalTargetInfoCLSID = uuid("002a2de9-8bb6-484d-980f-7e4ad4084715"); // defined in config.d

const GUID    g_VisualDHelperCLSID       = uuid("002a2de9-8bb6-484d-aa10-7e4ad4084715");
const GUID    g_VisualCHelperCLSID       = uuid("002a2de9-8bb6-484d-aa11-7e4ad4084715");
const GUID    g_VisualDHelper15CLSID     = uuid("002a2de9-8bb6-484d-aa15-7e4ad4084715");

// Debug engine used to drive the DMD CTFE interpreter through the Debug Adapter Protocol
const GUID    g_ctfeDebugEngineCLSID     = uuid("002a2de9-8bb6-484d-982a-7e4ad4084715");

// more guids in propertypage.d starting with 9810

const LanguageProperty[] g_languageProperties =
[
	// see http://msdn.microsoft.com/en-us/library/bb166421.aspx
	{ "RequestStockColors"w,           0 },
	{ "ShowCompletion"w,               1 },
	{ "ShowSmartIndent"w,              1 },
	{ "ShowHotURLs"w,                  1 },
	{ "Default to Non Hot URLs"w,      1 },
	{ "DefaultToInsertSpaces"w,        0 },
	{ "ShowDropdownBarOption"w,        1 },
	{ "Single Code Window Only"w,      1 },
	{ "EnableAdvancedMembersOption"w,  1 },
	{ "Support CF_HTML"w,              0 },
	{ "EnableLineNumbersOption"w,      1 },
	{ "HideAdvancedMembersByDefault"w, 0 },
	{ "ShowBraceCompletion"w,          1 },

];

///////////////////////////////////////////////////////////////////////
void global_init()
{
	// avoid cyclic init dependencies
	initWinControls(g_hInst);
	LanguageService.shared_static_this();
	CHierNode.shared_static_this();
	CHierNode.shared_static_this_typeHolder();
	automation_shared_static_this_typeHolder();
	Project.shared_static_this_typeHolder();
}

void global_exit()
{
	VCConfig_shared_static_dtor();
	LanguageService.shared_static_dtor();
	CHierNode.shared_static_dtor_typeHolder();
	automation_shared_static_dtor_typeHolder();
	Project.shared_static_dtor_typeHolder();
	Package.s_instance = null;
}

///////////////////////////////////////////////////////////////////////
__gshared HINSTANCE g_hInst;

__gshared int g_dllRefCount;

extern(Windows)
HRESULT DllCanUnloadNow()
{
	return (g_dllRefCount == 0) ? S_OK : S_FALSE;
}

extern(Windows)
HRESULT DllGetClassObject(CLSID* rclsid, IID* riid, LPVOID* ppv)
{
	logCall("DllGetClassObject(rclsid=%s, riid=%s)", _toLog(rclsid), _toLog(riid));

	if(*rclsid == g_packageCLSID)
	{
		auto factory = newCom!ClassFactory;
		return factory.QueryInterface(riid, ppv);
	}
	if(*rclsid == g_unmarshalEnumOutCLSID)
	{
		DEnumOutFactory eof = newCom!DEnumOutFactory;
		return eof.QueryInterface(riid, ppv);
	}
	static if(is(typeof(g_unmarshalTargetInfoCLSID))) if(*rclsid == g_unmarshalTargetInfoCLSID)
	{
		TargetInfoFactory eof = newCom!TargetInfoFactory;
		return eof.QueryInterface(riid, ppv);
	}
	if(*rclsid == g_ProjectItemWizardCLSID)
	{
		auto wiz = newCom!WizardFactory;
		return wiz.QueryInterface(riid, ppv);
	}
	if(PropertyPageFactory factory = PropertyPageFactory.create(rclsid))
		return factory.QueryInterface(riid, ppv);

	return E_NOINTERFACE;
}

///////////////////////////////////////////////////////////////////////
class ClassFactory : DComObject, IClassFactory
{
	this() {}

	override HRESULT QueryInterface(const IID* riid, void** pvObject)
	{
		if(queryInterface2!(IClassFactory) (this, IID_IClassFactory, riid, pvObject))
			return S_OK;
		return super.QueryInterface(riid, pvObject);
	}

	override HRESULT CreateInstance(IUnknown UnkOuter, const IID* riid, void** pvObject)
	{
		logCall("%s.CreateInstance(riid=%s)", this, _toLog(riid));

		if(*riid == g_languageCLSID)
		{
			assert(!UnkOuter);
			LanguageService service = newCom!LanguageService(null);
			return service.QueryInterface(riid, pvObject);
		}
		if(*riid == IVsPackage.iid)
		{
			assert(!UnkOuter);
			Package pkg = newCom!Package;
			return pkg.QueryInterface(riid, pvObject);
		}
		if(*riid == g_unmarshalEnumOutCLSID)
		{
			assert(!UnkOuter);
			DEnumOutputs eo = newCom!DEnumOutputs(null, 0);
			return eo.QueryInterface(riid, pvObject);
		}
		static if(is(typeof(g_unmarshalTargetInfoCLSID))) if(*riid == g_unmarshalTargetInfoCLSID)
		{
			assert(!UnkOuter);
			auto pti = newCom!ProfilerTargetInfo(null);
			return pti.QueryInterface(riid, pvObject);
		}
		return S_FALSE;
	}

	override HRESULT LockServer(const BOOL fLock)
	{
		if(fLock)
			InterlockedIncrement(&g_dllRefCount);
		else
			InterlockedDecrement(&g_dllRefCount);
		return S_OK;
	}

	int lockCount;
}

///////////////////////////////////////////////////////////////////////

static const GUID SOleComponentManager_iid = { 0x000C060B,0x0000,0x0000,[ 0xC0,0x00,0x00,0x00,0x00,0x00,0x00,0x46 ] };

///////////////////////////////////////////////////////////////////////
class Package : DisposingComObject,
		IVsPackage,
		IServiceProvider,
		IVsInstalledProduct,
		IOleCommandTarget,
		IOleComponent,
		IVsPersistSolutionProps // inherits IVsPersistSolutionOpts
{
	__gshared Package s_instance;

	this()
	{
		s_instance = this;
		mOptions = new GlobalOptions();
		mLangsvc = addref(newCom!LanguageService(this));
		mProjFactory = addref(newCom!ProjectFactory(this));
		mLibInfos = new LibraryInfos();
		mCheckMessages = new UpdateMessages();
	}

	~this()
	{
	}

	override HRESULT QueryInterface(const IID* riid, void** pvObject)
	{
		if(queryInterface!(IVsPackage) (this, riid, pvObject))
			return S_OK;
		if(queryInterface!(IServiceProvider) (this, riid, pvObject))
			return S_OK;
		if(queryInterface!(IVsInstalledProduct) (this, riid, pvObject))
			return S_OK;
		if(queryInterface!(IOleCommandTarget) (this, riid, pvObject))
			return S_OK;
		if(queryInterface!(IOleComponent) (this, riid, pvObject))
			return S_OK;
		if(queryInterface!(IVsPersistSolutionOpts) (this, riid, pvObject))
			return S_OK;
		if(queryInterface!(IVsPersistSolutionProps) (this, riid, pvObject))
			return S_OK;
		return super.QueryInterface(riid, pvObject);
	}

	override void Dispose()
	{
		disposeSearchHelperWnd();
		deleteVisualDOutputPane();

		Close();
		mLangsvc = release(mLangsvc);
		mProjFactory = release(mProjFactory);
		if(s_instance == this)
			s_instance = null;
	}

	// IVsPackage
	override int Close()
	{
		mixin(LogCallMix);

		if(mHostSP)
		{
			CloseLibraryManager();

			if(mLangServiceCookie)
			{
				IProfferService sc;
				if(mHostSP.QueryService(&IProfferService.iid, &IProfferService.iid, cast(void**)&sc) == S_OK)
				{
					if(mLangServiceCookie && sc.RevokeService(mLangServiceCookie) != S_OK)
					{
						OutputDebugLog("RevokeService(lang-service) failed");
					}
					sc.Release();
				}
				mLangServiceCookie = 0;
				if(mLangsvc)
					mLangsvc.Dispose(); // cannot call later because Package.mHostSP needed to query services
				mLangsvc = release(mLangsvc);
			}
			if(mProjFactoryCookie)
			{
				IVsRegisterProjectTypes projTypes;
				if(mHostSP.QueryService(&IVsRegisterProjectTypes.iid, &IVsRegisterProjectTypes.iid, cast(void**)&projTypes) == S_OK)
				{
					if(projTypes.UnregisterProjectType(mProjFactoryCookie) != S_OK)
					{
						OutputDebugLog("UnregisterProjectType() failed");
					}
					projTypes.Release();
				}
				mProjFactoryCookie = 0;
				mProjFactory = release(mProjFactory);
			}
			if (mComponentID != 0)
			{
				IOleComponentManager componentManager;
				if(mHostSP.QueryService(&SOleComponentManager_iid, &IOleComponentManager.iid, cast(void**)&componentManager) == S_OK)
				{
					scope(exit) release(componentManager);
					componentManager.FRevokeComponent(mComponentID);
					mComponentID = 0;
				}
			}
			if (mTaskProviderCookie != 0)
			{
				if (auto taskList = queryService!(IVsTaskList))
				{
					scope(exit) release(taskList);
					taskList.UnregisterTaskProvider(mTaskProviderCookie);
					mTaskProvider = null;
					mTaskProviderCookie = 0;
				}
			}
			if (mErrorProviderCookie != 0)
			{
				if (auto errorList = queryService!(SVsErrorList, IVsTaskList))
				{
					scope(exit) release(errorList);
					errorList.UnregisterTaskProvider(mErrorProviderCookie);
					mErrorProvider = null;
					mErrorProviderCookie = 0;
				}
			}

			mHostSP = release(mHostSP);
		}
		return S_OK;
	}

	override int CreateTool(const GUID* rguidPersistenceSlot)
	{
		mixin(LogCallMix);
		return E_NOTIMPL;
	}
	override int GetAutomationObject(const wchar* pszPropName, IDispatch* ppDisp)
	{
		mixin(LogCallMix);
		return E_NOTIMPL;
	}

	override int GetPropertyPage(const GUID* rguidPage, VSPROPSHEETPAGE* ppage)
	{
		mixin(LogCallMix2);

		ResizablePropertyPage tpp;
		if(*rguidPage == g_DmdDirPropertyPage)
			tpp = newCom!DmdDirPropertyPage(mOptions);
		else if(*rguidPage == g_GdcDirPropertyPage)
			tpp = newCom!GdcDirPropertyPage(mOptions);
		else if(*rguidPage == g_LdcDirPropertyPage)
			tpp = newCom!LdcDirPropertyPage(mOptions);
		else if(*rguidPage == g_DubPropertyPage)
			tpp = newCom!DubPropertyPage(mOptions);
		else if(*rguidPage == g_CmdLinePropertyPage)
			tpp = newCom!CmdLinePropertyPage(mOptions);
		else if(*rguidPage == g_UpdatePropertyPage)
			tpp = newCom!UpdatePropertyPage(mOptions);
		else if(*rguidPage == g_ToolsProperty2Page)
			tpp = newCom!ToolsProperty2Page(mOptions);
		else if(*rguidPage == g_ColorizerPropertyPage)
			tpp = newCom!ColorizerPropertyPage(mOptions);
		else if(*rguidPage == g_IntellisensePropertyPage)
			tpp = newCom!IntellisensePropertyPage(mOptions);
		else if(*rguidPage == g_MagoPropertyPage)
			tpp = newCom!MagoPropertyPage();
		else
			return E_NOTIMPL;

		PROPPAGEINFO pageInfo;
		pageInfo.cb = PROPPAGEINFO.sizeof;
		tpp.GetPageInfo(&pageInfo);
		*ppage = VSPROPSHEETPAGE.init;
		ppage.dwSize = VSPROPSHEETPAGE.sizeof;
		auto win = new PropertyWindow(null, WS_OVERLAPPED, "Visual D Settings", tpp);
		win.setRect(0, 0, pageInfo.size.cx, pageInfo.size.cy);
		ppage.hwndDlg = win.hwnd;

		RECT r;
		win.GetWindowRect(&r);
		tpp._Activate(win, &r, false);
		tpp.SetWindowSize(0, 0, pageInfo.size.cx, pageInfo.size.cy);
		addref(tpp);

		win.destroyDelegate = delegate void(Widget w)
		{
			if(auto o = tpp)
			{
				tpp = null;
				o.Deactivate();
				release(o);
			}
		};
		win.applyDelegate = delegate void(Widget w)
		{
			tpp.Apply();
		};
		return S_OK;
	}

	override int QueryClose(int* pfCanClose)
	{
		mixin(LogCallMix2);
		*pfCanClose = 1;
		return S_OK;
	}
	override int ResetDefaults(const uint grfFlags)
	{
		mixin(LogCallMix);
		return E_NOTIMPL;
	}
	override int SetSite(IServiceProvider psp)
	{
		mixin(LogCallMix);

		mHostSP = release(mHostSP);
		mHostSP = addref(psp);

		IProfferService sc;
		if(mHostSP.QueryService(&IProfferService.iid, &IProfferService.iid, cast(void**)&sc) == S_OK)
		{
			if(sc.ProfferService(&g_languageCLSID, this, &mLangServiceCookie) != S_OK)
			{
				OutputDebugLog("ProfferService(language-service) failed");
			}
			sc.Release();
		}
version(none)
{
	// getting the debugger here causes crashes when installing/uninstalling other plugins
	//  command line used by installer: devenv /setup /NoSetupVSTemplates
		IVsDebugger debugger;
		if(mHostSP.QueryService(&IVsDebugger.iid, &IVsDebugger.iid, cast(void**)&debugger) == S_OK)
		{
			mLangsvc.setDebugger(debugger);
			debugger.Release();
		}
}
		IVsRegisterProjectTypes projTypes;
		if(mHostSP.QueryService(&IVsRegisterProjectTypes.iid, &IVsRegisterProjectTypes.iid, cast(void**)&projTypes) == S_OK)
		{
			if(projTypes.RegisterProjectType(&g_projectFactoryCLSID, mProjFactory, &mProjFactoryCookie) != S_OK)
			{
				OutputDebugLog("RegisterProjectType() failed");
			}
			projTypes.Release();
		}

		mOptions.initFromRegistry();

		mOptions.checkTemplateCache();

		// debug dumpFontsAndColors();

		//register with ComponentManager for Idle processing
		IOleComponentManager componentManager;
		if(mHostSP.QueryService(&SOleComponentManager_iid, &IOleComponentManager.iid, cast(void**)&componentManager) == S_OK)
		{
			scope(exit) release(componentManager);
			if (mComponentID == 0)
			{
				OLECRINFO crinfo;
				crinfo.cbSize = crinfo.sizeof;
				crinfo.grfcrf = olecrfNeedPeriodicIdleTime | olecrfNeedAllActiveNotifs | olecrfNeedSpecActiveNotifs;
				crinfo.grfcadvf = olecadvfModal | olecadvfRedrawOff | olecadvfWarningsOff;
				crinfo.uIdleTimeInterval = 500;
				if(!componentManager.FRegisterComponent(this, &crinfo, &mComponentID))
					OutputDebugLog("FRegisterComponent failed");
			}
		}
		InitLibraryManager();

		if (auto taskList = queryService!(IVsTaskList))
		{
			scope(exit) release(taskList);
			mTaskProvider = newCom!TaskProvider(false);
			if (taskList.RegisterTaskProvider (mTaskProvider, &mTaskProviderCookie) != S_OK)
				mTaskProvider = null;
			else
				taskList.RefreshTasks(mTaskProviderCookie);
		}

		if (auto errorList = queryService!(SVsErrorList, IVsTaskList))
		{
			scope(exit) release(errorList);
			mErrorProvider = newCom!TaskProvider(true);
			if (errorList.RegisterTaskProvider (mErrorProvider, &mErrorProviderCookie) != S_OK)
				mErrorProvider = null;
			else
				errorList.RefreshTasks(mErrorProviderCookie);
		}

		initSearchHelperWnd();

		return S_OK; // E_NOTIMPL;
	}

	// IServiceProvider
	override int QueryService(const GUID* guidService, const IID* riid, void ** ppvObject)
	{
		mixin(LogCallMix);

		if(mLangsvc && *guidService == g_languageCLSID)
			return mLangsvc.QueryInterface(riid, ppvObject);
		if(mProjFactory && *guidService == g_projectFactoryCLSID)
			return mProjFactory.QueryInterface(riid, ppvObject);

		return E_NOTIMPL;
	}

	// IVsInstalledProduct
	override int get_IdBmpSplash(uint* pIdBmp)
	{
		mixin(LogCallMix);
		*pIdBmp = BMP_SPLASHSCRN;
		return S_OK;
	}

	override int get_OfficialName(BSTR* pbstrName)
	{
		logCall("%s.ProductID(pbstrName=%s)", this, pbstrName);
		*pbstrName = allocwBSTR(g_packageName);
		return S_OK;
	}
	override int get_ProductID(BSTR* pbstrPID)
	{
		logCall("%s.ProductID(pbstrPID=%s)", this, pbstrPID);
		*pbstrPID = allocBSTR(full_version);
		return S_OK;
	}
	override int get_ProductDetails(BSTR* pbstrProductDetails)
	{
		logCall("%s.ProductDetails(pbstrPID=%s)", this, pbstrProductDetails);
		*pbstrProductDetails = allocBSTR ("Integration of the D Programming Language into Visual Studio");
		return S_OK;
	}

	override int get_IdIcoLogoForAboutbox(uint* pIdIco)
	{
		logCall("%s.IdIcoLogoForAboutbox(pIdIco=%s)", this, pIdIco);
		*pIdIco = ICON_ABOUTBOX;
		return S_OK;
	}

	// IOleCommandTarget //////////////////////////////////////
	override int QueryStatus(const GUID *pguidCmdGroup, const uint cCmds,
	                         OLECMD *prgCmds, OLECMDTEXT *pCmdText)
	{
		mixin(LogCallMix);

		for (uint i = 0; i < cCmds; i++)
		{
			if(g_commandSetCLSID == *pguidCmdGroup)
			{
				switch(prgCmds[i].cmdID)
				{
				case CmdSearchFile:
				case CmdSearchSymbol:
				case CmdSearchTokNext:
				case CmdSearchTokPrev:
				case CmdReplaceTokens:
				case CmdConvWizard:
				case CmdDustMite:
				case CmdBuildPhobos:
				case CmdShowProfile:
				case CmdShowDisasm:
				case CmdShowLangPage:
				case CmdShowWebsite:
				case CmdDelLstFiles:
				case CmdResetVDServer:
				case CmdStepOverForeach:
				case CmdStartCtfeDebug:
					prgCmds[i].cmdf = OLECMDF_SUPPORTED | OLECMDF_ENABLED;
					break;
				case CmdConvertAllVcxproj:
					// the solution menu entry is only offered when the solution has projects to convert
					prgCmds[i].cmdf = OLECMDF_SUPPORTED;
					prgCmds[i].cmdf |= solutionHasVisualDProjects() ? OLECMDF_ENABLED : OLECMDF_INVISIBLE;
					break;
				case CmdDubPackages:
					// the dub package window is only offered for a project that uses dub,
					// or, when no project is selected, when the solution has such a project
					prgCmds[i].cmdf = OLECMDF_SUPPORTED;
					prgCmds[i].cmdf |= dubManifestInSelection() ? OLECMDF_ENABLED : OLECMDF_INVISIBLE;
					break;
				case CmdNewPackage:
				case CmdNewFilter:
				case CmdConvertVcxproj:
					// these are implemented by the Visual D project hierarchy, which the shell
					// does not query for projects of other types, so they are declined there
					prgCmds[i].cmdf = OLECMDF_SUPPORTED;
					prgCmds[i].cmdf |= selectionIsVisualDProject() ? OLECMDF_ENABLED : OLECMDF_INVISIBLE;
					break;
				case CmdDubUpgrade:
				case CmdDubRefresh:
					// likewise, but only for the Visual D projects that use dub
					prgCmds[i].cmdf = OLECMDF_SUPPORTED;
					prgCmds[i].cmdf |= selectionUsesDub() ? OLECMDF_ENABLED : OLECMDF_INVISIBLE;
					break;
				default:
					prgCmds[i].cmdf = OLECMDF_SUPPORTED;
					break;
				}
			}
		}
		return S_OK;
	}

	override int Exec( /* [unique][in] */ const GUID *pguidCmdGroup,
	          /* [in] */ const uint nCmdID,
	          /* [in] */ const uint nCmdexecopt,
	          /* [unique][in] */ const VARIANT *pvaIn,
	          /* [unique][out][in] */ VARIANT *pvaOut)
	{
		if(g_commandSetCLSID != *pguidCmdGroup)
			return OLECMDERR_E_NOTSUPPORTED;

		if(nCmdID == CmdSearchSymbol)
		{
			showSearchWindow(false);
			return S_OK;
		}
		if(nCmdID == CmdSearchFile)
		{
			showSearchWindow(true);
			return S_OK;
		}
		if(nCmdID == CmdSearchTokNext)
		{
			findNextTokenReplace(false);
			return S_OK;
		}
		if(nCmdID == CmdSearchTokPrev)
		{
			findNextTokenReplace(true);
			return S_OK;
		}
		if(nCmdID == CmdReplaceTokens)
		{
			showTokenReplaceWindow(true);
			return S_OK;
		}
		if(nCmdID == CmdConvWizard)
		{
			showCppWizardWindow();
			return S_OK;
		}
		if(nCmdID == CmdBuildPhobos)
		{
			mOptions.buildPhobosBrowseInfo();
			mLibInfos.updateDefinitions();
			return S_OK;
		}
		if(nCmdID == CmdDustMite)
		{
			return DustMiteProject();
		}
		if(nCmdID == CmdShowProfile)
		{
			showProfilerWindow();
			return S_OK;
		}
		if(nCmdID == CmdShowDisasm)
		{
			showDisasmWindow();
			return S_OK;
		}
		if(nCmdID == CmdShowLangPage)
		{
			openSettingsPage(g_IntellisensePropertyPage);
			return S_OK;
		}
		if(nCmdID == CmdShowWebsite)
		{
			if(dte2.DTE2 spvsDTE = GetDTE())
			{
				scope(exit) release(spvsDTE);
				spvsDTE.ExecuteCommand("View.WebBrowser"w.ptr, "http://rainers.github.io/visuald/visuald/StartPage.html"w.ptr);
			}
			return S_OK;
		}
		if(nCmdID == CmdDelLstFiles)
		{
			GetGlobalOptions().DeleteCoverageFiles();
			return S_OK;
		}
		if(nCmdID == CmdResetVDServer)
		{
			VDServerClient.restartServer = true;
			return S_OK;
		}
		if(nCmdID == CmdStepOverForeach)
		{
			return Package.GetLanguageService().ExecuteStepOverForeach();
		}
		if(nCmdID == CmdStartCtfeDebug)
		{
			return StartCtfeDebug();
		}
		if(nCmdID == CmdConvertAllVcxproj)
		{
			return OnCmdConvertAllVcxproj();
		}
		if(nCmdID == CmdDubPackages)
		{
			showDubWindow();
			return S_OK;
		}
		return OLECMDERR_E_NOTSUPPORTED;
	}

	string getInstalledVersion(CheckProduct prod)
	{
		auto opts = GetGlobalOptions();
		switch(prod)
		{
			case CheckProduct.VisualD:
				return full_version;
			case CheckProduct.DMD:
				return opts.DMD.getCompilerVersionLabel(opts.DMD.InstallDir);
			case CheckProduct.LDC:
				return opts.LDC.getCompilerVersionLabel(opts.LDC.InstallDir);
			default:
				return null;
		}
	}

	float getInstalledVersionFloat(CheckProduct prod)
	{
		auto opts = GetGlobalOptions();
		string ver;
		switch(prod)
		{
			case CheckProduct.VisualD:
				ver = pkg_version;
				break;
			case CheckProduct.DMD:
				ver = opts.DMD.getCompilerVersionLabel(opts.DMD.InstallDir);
				auto pos = ver.indexOf("v2");
				if (pos < 0)
					return 0;
				ver = ver[pos+1..$];
				break;
			case CheckProduct.LDC:
				ver = opts.LDC.getCompilerVersionLabel(opts.LDC.InstallDir);
				auto pos = ver.indexOf("1.");
				if (pos < 0)
					return 0;
				ver = ver[pos..$];
				break;
			default:
				return 0;
		}
		return parse!float(ver) + 1e-5; // avoid rounding issues when comparing to
	}

	// The DMD frontend version the given compiler is based on, as a float, or 0 if it
	// can't be determined. LDC embeds a specific DMD release (reported in its version
	// banner as "based on DMD v..."), so the frontend version to emulate is that
	// release; for any other compiler this is the installed DMD version. Used to select
	// the dmdserver that matches the configured compiler.
	float getDmdFrontendVersionFloat(ubyte compiler)
	{
		if (compiler == Compiler.LDC)
		{
			float v = GetGlobalOptions().LDC.getDmdBaseVersionFloat();
			if (v > 0)
				return v;
		}
		return getInstalledVersionFloat(CheckProduct.DMD);
	}

	extern(D) void checkUpdates()
	{
		auto opts = GetGlobalOptions();

		enum Result { kNotSet, kBinaryExists, kBinaryMissing }
		Result checkInstalledBinary(CheckProduct prod)
		{
			string exe;
			switch(prod)
			{
				case CheckProduct.DMD:
					exe = opts.DMD.getCompilerPath(opts.DMD.InstallDir);
					break;
				case CheckProduct.GDC:
					exe = opts.GDC.getCompilerPath(opts.GDC.InstallDir);
					break;
				case CheckProduct.LDC:
					exe = opts.LDC.getCompilerPath(opts.LDC.InstallDir);
					break;
				default:
					return Result.kNotSet;
			}
			if (exe.empty)
				return Result.kNotSet;
			if (std.file.exists(exe))
				return Result.kBinaryExists;
			return Result.kBinaryMissing;
		}

		void showMissingBinaryInfo(CheckProduct prod)
		{
			switch(prod)
			{
				case CheckProduct.DMD:
					mCheckMessages.addMessage("Visual D: DMD installation directory invalid", "Goto DMD Setup Page",
											  (int) { openSettingsPage(g_DmdDirPropertyPage); return true; });
					break;
				case CheckProduct.LDC:
					mCheckMessages.addMessage("Visual D: LDC installation directory invalid", "Goto LDC Setup Page",
											  (int) { openSettingsPage(g_LdcDirPropertyPage); return true; });
					break;
				default:
					break;
			}
		}

		string checkProduct(CheckProduct prod, ubyte freq)
		{
			if (prod != CheckProduct.VisualD)
			{
				auto res = checkInstalledBinary(prod);
				if (res == Result.kNotSet)
					return null;

				if (res == Result.kBinaryMissing)
				{
					showMissingBinaryInfo(prod);
					return null;
				}
			}

			CheckFrequency frequency = cast(CheckFrequency)freq;
			if (frequency == CheckFrequency.Never)
				return null;

			auto info = checkForUpdate(prod, toDuration(frequency), frequency);
			if (!info || !info.updated)
				return null;

			string ver = getInstalledVersion(prod);
			if (extractVersion(ver) >= extractVersion(info.name))
				return null;
			return info.name;
		}

		string[3] msgs;
		msgs[0] = checkProduct(CheckProduct.VisualD, opts.checkUpdatesVisualD);
		msgs[1] = checkProduct(CheckProduct.DMD, opts.checkUpdatesDMD);
		msgs[2] = checkProduct(CheckProduct.LDC, opts.checkUpdatesLDC);

		string message;
		int cnt = 0;
		foreach(m; msgs)
			if (m)
			{
				if (!message.empty)
					message ~= ", ";
				message ~= m;
				cnt++;
			}

		if (cnt > 1)
			message = "Visual D: New updates available: " ~ message;
		else if (cnt > 0)
			message = "Visual D: New update available: " ~ message;

		if (message)
			mCheckMessages.addMessage(message, "Goto Update Page",
									  (int) { openSettingsPage(g_UpdatePropertyPage); return true; });
	}

	void idleCheckUpdates()
	{
		if (!mHasMadeUpdateCheck)
		{
			import core.thread;
			mHasMadeUpdateCheck = true;
			new Thread(&checkUpdates).start();
		}
		else if (mCheckMessages.hasMessages())
		{
			mCheckMessages.showMessages();
		}

		if (mSaveOptionsInIdle)
		{
			mSaveOptionsInIdle = false;
			mOptions.saveToRegistry();
		}
	}

	void deferSaveOptions()
	{
		mSaveOptionsInIdle = true;
	}

	// IOleComponent Methods
	BOOL FDoIdle(const OLEIDLEF grfidlef)
	{
		if(mWantsUpdateLibInfos)
		{
			mWantsUpdateLibInfos = false;
			Package.GetLibInfos().updateDefinitions();
		}
		OutputPaneBuffer.flush();

		idleCheckUpdates();

		if (mLangsvc.OnIdle())
			return true;

		return false;
	}

	void Terminate()
	{
	}
	BOOL FPreTranslateMessage(MSG* msg)
	{
		return FALSE;
	}
	void OnEnterState(const OLECSTATE uStateID, const BOOL fEnter)
	{
	}
	void OnAppActivate(const BOOL fActive, const DWORD dwOtherThreadID)
	{
	}
	void OnLoseActivation()
	{
	}
	void OnActivationChange(/+[in]+/ IOleComponent pic,
							const BOOL fSameComponent,
							const const( OLECRINFO)*pcrinfo,
							const BOOL fHostIsActivating,
							const const( OLECHOSTINFO)*pchostinfo,
							const DWORD dwReserved)
	{
	}
	BOOL FReserved1(const DWORD dwReserved, const UINT message, const WPARAM wParam, const LPARAM lParam)
	{
		return TRUE;
	}

	BOOL FContinueMessageLoop(const OLELOOP uReason, const void *pvLoopData, const MSG *pMsgPeeked)
	{
		return 1;
	}
	BOOL FQueryTerminate( const BOOL fPromptUser)
	{
		return 1;
	}
	HWND HwndGetWindow(const OLECWINDOW dwWhich, const DWORD dwReserved)
	{
		return null;
	}

	/////////////////////////////////////////////////////////////
	// IVsPersistSolutionOpts (writes to suo file)

	enum slnPersistenceOpts  = "VisualDProjectSolutionOptions"w;

	HRESULT SaveUserOptions(IVsSolutionPersistence pPersistence)
	{
		mixin(LogCallMix);
		return pPersistence.SavePackageUserOpts(this, slnPersistenceOpts.ptr);
	}
	HRESULT LoadUserOptions(IVsSolutionPersistence pPersistence, const VSLOADUSEROPTS grfLoadOpts)
	{
		mixin(LogCallMix);
		return pPersistence.LoadPackageUserOpts(this, slnPersistenceOpts.ptr);
	}

	///////////////////////////
	static HRESULT writeUint(IStream pStream, uint num)
	{
		ULONG written;
		HRESULT hr = pStream.Write(&num, num.sizeof, &written);
		if(hr == S_OK && written != num.sizeof)
			hr = E_FAIL;
		return hr;
	}
	static HRESULT writeGUID(IStream pStream, ref const GUID uid)
	{
		ULONG written;
		HRESULT hr = pStream.Write(&uid, uid.sizeof, &written);
		if(hr == S_OK && written != uid.sizeof)
			hr = E_FAIL;
		return hr;
	}
	static HRESULT writeString(IStream pStream, string s)
	{
		if(HRESULT hr = writeUint(pStream, cast(uint) s.length))
			return hr;

		ULONG written;
		HRESULT hr = pStream.Write(s.ptr, s.ilength, &written);
		if(hr == S_OK && written != s.length)
			hr = E_FAIL;
		return hr;
	}
	static HRESULT writeConfig(IStream pStream, Config cfg)
	{
		if(auto hr = writeString(pStream, cfg.getName()))
			return hr;
		if(auto hr = writeString(pStream, cfg.getPlatform()))
			return hr;

		xml.Document doc = xml.newDocument("SolutionOptions");
		cfg.GetProjectOptions().writeDebuggerXML(doc);
		string[] result = xml.writeDocument(doc);
		string res = std.string.join(result, "\n");
		if(auto hr = writeString(pStream, res))
			return hr;

		return S_OK;
	}
	///////////////////////////
	static HRESULT readRaw(IStream pStream, void* p, uint size)
	{
		ULONG read;
		HRESULT hr = pStream.Read(p, size, &read);
		if(hr == S_OK && read != size)
			hr = E_FAIL;
		return hr;
	}
	static HRESULT readUint(IStream pStream, ref uint num)
	{
		return readRaw(pStream, &num, num.sizeof);
	}
	static HRESULT readGUID(IStream pStream, ref GUID uid)
	{
		return readRaw(pStream, &uid, uid.sizeof);
	}
	static HRESULT readString(IStream pStream, ref string s)
	{
		uint len;
		if(HRESULT hr = readUint(pStream, len))
			return hr;

		if(len == -1)
			return S_FALSE;
		char[] buf = new char[len];
		HRESULT hr = readRaw(pStream, buf.ptr, len);
		s = assumeUnique(buf);
		return hr;
	}
	static HRESULT skip(IStream pStream, uint len)
	{
		char[256] buf;
		for(; len >= buf.sizeof; len -= buf.sizeof)
			if(auto hr = readRaw(pStream, buf.ptr, buf.sizeof))
				return hr;

		if(len > 0)
			if(auto hr = readRaw(pStream, buf.ptr, len))
				return hr;
		return S_OK;
	}

	HRESULT WriteUserOptions(IStream pOptionsStream, const LPCOLESTR pszKey)
	{
		mixin(LogCallMix);

		auto srpSolution = queryService!(IVsSolution);
		if(srpSolution)
		{
			scope(exit) release(srpSolution);
			IEnumHierarchies pEnum;
			if(srpSolution.GetProjectEnum(EPF_LOADEDINSOLUTION|EPF_MATCHTYPE, &g_projectFactoryCLSID, &pEnum) == S_OK)
			{
				scope(exit) release(pEnum);
				IVsHierarchy pHierarchy;
				while(pEnum.Next(1, &pHierarchy, null) == S_OK)
				{
					scope(exit) release(pHierarchy);
					if(IVsGetCfgProvider getCfgProvider = qi_cast!IVsGetCfgProvider(pHierarchy))
					{
						scope(exit) release(getCfgProvider);
						IVsCfgProvider cfgProvider;
						if(getCfgProvider.GetCfgProvider(&cfgProvider) == S_OK)
						{
							scope(exit) release(cfgProvider);

							GUID uid;
							pHierarchy.GetGuidProperty(VSITEMID_ROOT, VSHPROPID_ProjectIDGuid, &uid);
							if(auto hr = writeGUID(pOptionsStream, uid))
								return hr;

							ULONG cnt;
							if(cfgProvider.GetCfgs(0, null, &cnt, null) == S_OK)
							{
								IVsCfg[] cfgs = new IVsCfg[cnt];
								scope(exit) foreach(c; cfgs) release(c);
								if(cfgProvider.GetCfgs(cnt, cfgs.ptr, &cnt, null) == S_OK)
								{
									foreach(c; cfgs)
									{
										if(Config cfg = qi_cast!Config(c))
										{
											scope(exit) release(cfg);
											if(auto hr = writeConfig(pOptionsStream, cfg))
												return hr;
										}
									}
								}
							}
							// length -1 as end marker
							if(auto hr = writeUint(pOptionsStream, -1))
								return hr;
						}
					}
				}
			}
			GUID uid; // empty GUID as end marker of projects
			if(auto hr = writeGUID(pOptionsStream, uid))
				return hr;

			version(writeSearchPaneState)
			{
				// now followed by more chunks with (iid,length) heaser
				if(auto win = getSearchPane(false))
				{
					if(auto hr = writeGUID(pOptionsStream, SearchPane.iid))
						return hr;
					if(HRESULT hr = win.SaveViewState(pOptionsStream))
						return hr;
				}
				// empty GUID as end marker
				if(auto hr = writeGUID(pOptionsStream, uid))
					return hr;
			}
		}
		return S_OK;
	}

	HRESULT ReadUserOptions(IStream pOptionsStream, const LPCOLESTR pszKey)
	{
 		mixin(LogCallMix);
		auto srpSolution = queryService!(IVsSolution);
		if(!srpSolution)
			return E_FAIL;
		scope(exit) release(srpSolution);

		GUID uid;
		for(;;)
		{
			if(auto hr = readGUID(pOptionsStream, uid))
				return hr;
			if(uid == GUID_NULL)
				break;

			IVsHierarchy pHierarchy;
			if (HRESULT hr = srpSolution.GetProjectOfGuid(&uid, &pHierarchy))
				return hr;

			scope(exit) release(pHierarchy);
			IVsGetCfgProvider getCfgProvider = qi_cast!IVsGetCfgProvider(pHierarchy);
			if (!getCfgProvider)
				return E_FAIL;
			scope(exit) release(getCfgProvider);

			IVsCfgProvider cfgProvider;
			if(auto hr = getCfgProvider.GetCfgProvider(&cfgProvider))
				return hr;
			scope(exit) release(cfgProvider);

			IVsCfgProvider2 cfgProvider2 = qi_cast!IVsCfgProvider2(cfgProvider);
			if(!cfgProvider2)
				return E_FAIL;
			scope(exit) release(cfgProvider2);

			for(;;)
			{
				string name, platform, xmltext;
				HRESULT hrName = readString(pOptionsStream, name);
				if(hrName == S_FALSE)
					break;
				if(hrName != S_OK)
					return hrName;
				if (auto hr = readString(pOptionsStream, platform))
					return hr;
				if (auto hr = readString(pOptionsStream, xmltext))
					return hr;

				IVsCfg pCfg;
				if (cfgProvider2.GetCfgOfName(_toUTF16z(name), _toUTF16z(platform), &pCfg) == S_OK)
				{
					scope(exit) release(pCfg);
					if(Config cfg = qi_cast!Config(pCfg))
					{
						scope(exit) release(cfg);
						try
						{
							xmltext = `<?xml version="1.0" encoding="UTF-8" standalone="yes" ?>` ~ xmltext;
							xml.Document doc = xml.readDocument(xmltext);
							cfg.GetProjectOptions().parseXML(doc);
						}
						catch(Exception e)
						{
							writeToBuildOutputPane(e.toString());
							logCall(e.toString());
						}
					}
				}
			}
		}

		version(writeSearchPaneState)
		while(readGUID(pOptionsStream, uid) == S_OK)
		{
			if(uid == GUID_NULL)
				break;
			if (uid == SearchPane.iid)
			{
				if(auto win = getSearchPane(true))
				{
					if(HRESULT hr = win.LoadViewState(pOptionsStream))
						return hr;
					continue;
				}
			}
			// skip chunk
			uint len;
			if(HRESULT hr = readUint(pOptionsStream, len))
				return hr;
			if(HRESULT hr = skip(pOptionsStream, len))
			   return hr;
		}
		return S_OK;
	}

	/////////////////////////////////////////////////////////////
	// IVsPersistSolutionProps (writes to sln file)

	enum slnPersistenceKey   = "VisualDProjectSolutionProperties"w;
	enum slnPersistenceValue = "TestValue"w;

	override HRESULT QuerySaveSolutionProps(IVsHierarchy pHierarchy, VSQUERYSAVESLNPROPS *pqsspSave)
	{
		mixin(LogCallMix);
		Project prj = qi_cast!Project(pHierarchy);
		if(!prj)
			return E_NOINTERFACE;
		release(prj);
		*pqsspSave = QSP_HasNoProps;
		return S_OK;
	}
	override HRESULT SaveSolutionProps(IVsHierarchy pHierarchy, IVsSolutionPersistence pPersistence)
	{
		mixin(LogCallMix);
		return pPersistence.SavePackageSolutionProps(false, pHierarchy, this, slnPersistenceKey.ptr);
	}
	override HRESULT WriteSolutionProps(IVsHierarchy pHierarchy, const LPCOLESTR pszKey, IPropertyBag pPropBag)
	{
		mixin(LogCallMix);
		Project prj = qi_cast!Project(pHierarchy);
		if(!prj)
			return E_NOINTERFACE;
		release(prj);

		version(none)
		{
			VARIANT var;
			var.vt = VT_BSTR;
			var.bstrVal = allocBSTR("Test");
			HRESULT hr = pPropBag.Write(slnPersistenceValue.ptr, &var);
			freeBSTR(var.bstrVal);
		}
		return S_OK;
	}
	override HRESULT ReadSolutionProps(IVsHierarchy pHierarchy, const LPCOLESTR pszProjectName,
									   const LPCOLESTR pszProjectMk, const LPCOLESTR pszKey,
									   const BOOL fPreLoad, /+[in]+/ IPropertyBag pPropBag)
	{
		mixin(LogCallMix);
		if(slnPersistenceKey == to_wstring(pszKey))
		{
			VARIANT var;
			if(pPropBag.Read(slnPersistenceValue.ptr, &var, null) == S_OK)
			{
				if (var.vt == VT_BSTR)
				{
					string value = detachBSTR(var.bstrVal);
				}
			}
		}
		return S_OK;
	}
	override HRESULT OnProjectLoadFailure(IVsHierarchy pStubHierarchy, const LPCOLESTR pszProjectName,
										  const LPCOLESTR pszProjectMk, const LPCOLESTR pszKey)
	{
		mixin(LogCallMix);
		return S_OK;
	}

	/////////////////////////////////////////////////////////////
	HRESULT InitLibraryManager()
	{
		if (mOmLibraryCookie != 0) // already init-ed
			return E_UNEXPECTED;

		HRESULT hr = E_FAIL;
		if(auto om = queryService!(IVsObjectManager, IVsObjectManager2))
		{
			scope(exit) release(om);

			mLibrary = newCom!Library;
			hr = om.RegisterSimpleLibrary(mLibrary, &mOmLibraryCookie);
			if(SUCCEEDED(hr))
				mLibrary.Initialize();
		}
		return hr;
	}

	HRESULT CloseLibraryManager()
	{
		if (mOmLibraryCookie == 0) // already closed or not init-ed
			return S_OK;

		HRESULT hr = E_FAIL;
		if(auto om = queryService!(IVsObjectManager, IVsObjectManager2))
		{
			scope(exit) release(om);
			hr = om.UnregisterLibrary(mOmLibraryCookie);
			mLibrary.Close(); // attaches itself to SolutionEvents, so we need to break circular reference
			mLibrary = null;
		}
		mOmLibraryCookie = 0;
		return hr;
	}

	/////////////////////////////////////////////////////////////
	IServiceProvider getServiceProvider()
	{
		return mHostSP;
	}

	static LanguageService GetLanguageService()
	{
		assert(s_instance);
		return s_instance.mLangsvc;
	}

	static ProjectFactory GetProjectFactory()
	{
		assert(s_instance);
		return s_instance.mProjFactory;
	}

	static TaskProvider GetTaskProvider()
	{
		assert(s_instance);
		return s_instance.mTaskProvider;
	}

	static TaskProvider GetErrorProvider()
	{
		assert(s_instance);
		return s_instance.mErrorProvider;
	}

	static GlobalOptions GetGlobalOptions()
	{
		assert(s_instance);
		return s_instance.mOptions;
	}

	static LibraryInfos GetLibInfos()
	{
		assert(s_instance);
		return s_instance.mLibInfos;
	}

	static Library GetLibrary()
	{
		assert(s_instance);
		return s_instance.mLibrary;
	}

	static void scheduleUpdateLibrary()
	{
		assert(s_instance);
		s_instance.mWantsUpdateLibInfos = true;
	}

	// Generate the browse information of the runtime libraries that is missing
	// for the compilers used by the projects of the solution.
	static void buildBrowseInfo(Compiler[] compilers)
	{
		if(s_instance)
			s_instance.buildBrowseInfoAsync(compilers);
	}

	static void RefreshTaskList()
	{
		if (auto taskList = queryService!(IVsTaskList))
		{
			taskList.RefreshTasks(s_instance.mTaskProviderCookie);
			release(taskList);
		}
	}

	static void RefreshErrorList()
	{
		if (auto errorList = queryService!(SVsErrorList, IVsTaskList))
		{
			errorList.RefreshTasks(s_instance.mErrorProviderCookie);
			release(errorList);
		}
	}

	// Running the compiler over the sources of the runtime libraries takes a
	// while, so the missing browse information is generated on a background
	// thread and reported to the output window of Visual Studio.
	void buildBrowseInfoAsync(Compiler[] compilers)
	{
		import core.thread;

		if(mBrowseInfoRunning)
			return;

		string jsonPath = mOptions.browseInfoDir();
		if(!jsonPath.length)
			return;

		string[] tags;
		Compiler[] todo;
		foreach(compiler; compilers)
		{
			string tag = mOptions.getBrowseInfoTag(compiler);
			if(!tag.length || canFind(mBrowseInfoTags, tag))
				continue; // version unknown, or already built or attempted in this session
			mBrowseInfoTags ~= tag;
			tags ~= tag;
			todo ~= compiler;
		}
		if(!tags.length)
			return;

		if(!std.file.exists(jsonPath))
		{
			try
			{
				mkdirRecurse(jsonPath[0..$-1]); // normalized dir has trailing slash
			}
			catch(Exception)
				return;
		}

		mBrowseInfoRunning = true;
		OutputPaneBuffer.push("VisualD: building browse information for the D runtime libraries (" ~
			join(tags, ", ") ~ ")\n", false);
		auto thrd = new Thread(() => runBrowseInfoBuilds(todo, jsonPath));
		thrd.isDaemon = true;
		thrd.start();
	}

	// Runs on a background thread, so it must not call the COM interfaces of Visual Studio.
	void runBrowseInfoBuilds(Compiler[] compilers, string jsonPath)
	{
		bool success = false;
		foreach(compiler; compilers)
		{
			string tag = mOptions.getBrowseInfoTag(compiler);
			if(!tag.length)
				continue;

			string[] jsonFiles;
			string cmdline = mOptions.browseInfoScript(compiler, jsonPath, jsonFiles);
			if(!cmdline.length)
			{
				OutputPaneBuffer.push("VisualD: no runtime library sources found for " ~
					GlobalOptions.compilerId(compiler) ~ " in " ~ mOptions.compilerDirectories(compiler).InstallDir ~ "\n", false);
				continue;
			}

			string names = join(jsonFiles, ", ");
			string batfile = jsonPath ~ "buildjson-" ~ tag ~ ".bat";
			try
			{
				std.file.write(batfile, cmdline);
			}
			catch(Exception e)
			{
				OutputPaneBuffer.push("VisualD: cannot write " ~ batfile ~ ": " ~ e.msg ~ "\n", false);
				continue;
			}
			OutputPaneBuffer.push("VisualD: building " ~ names ~ "\n", false);
			if(runBatchScript(batfile))
			{
				OutputPaneBuffer.push("VisualD: building " ~ names ~ " successful\n", false);
				success = true;
			}
			else
				OutputPaneBuffer.push("VisualD: building " ~ names ~ " failed\n", false);
		}
		if(success)
			foreach(file; mOptions.removeLegacyBrowseInfoFiles())
				OutputPaneBuffer.push("VisualD: removed outdated browse information file " ~ file ~ "\n", false);
		OutputPaneBuffer.push("VisualD: done building browse information for the D runtime libraries\n", false);

		mBrowseInfoRunning = false;
		if(s_instance)
			s_instance.mWantsUpdateLibInfos = true; // load the newly generated json files
	}

	// Runs a batch script on the current thread and forwards its output.
	bool runBatchScript(string cmdfile)
	{
		import std.process : pipeProcess, Redirect, wait;

		try
		{
			auto pipes = pipeProcess([getCmdPath(), "/c", cmdfile],
				Redirect.stdout | Redirect.stderrToStdout, null, ExecConfig.suppressConsole);
			foreach(line; pipes.stdout.byLine) // read all output before waiting for the process
				OutputPaneBuffer.push(line.toUTF8 ~ "\n", false);
			return wait(pipes.pid) == 0;
		}
		catch(Throwable e)
		{
			OutputPaneBuffer.push("VisualD: " ~ e.msg ~ "\n", false);
			return false;
		}
	}

private:
	IServiceProvider mHostSP;
	uint             mLangServiceCookie;
	uint             mProjFactoryCookie;

	DWORD_PTR        mComponentID;

	LanguageService  mLangsvc;
	ProjectFactory   mProjFactory;

	TaskProvider     mTaskProvider;
	uint             mTaskProviderCookie;

	TaskProvider     mErrorProvider;
	uint             mErrorProviderCookie;

	uint             mOmLibraryCookie;

	GlobalOptions    mOptions;
	LibraryInfos     mLibInfos;
	Library          mLibrary;
	bool             mWantsUpdateLibInfos;

	bool             mBrowseInfoRunning;
	string[]         mBrowseInfoTags; // versions built or attempted during this session

	bool             mHasMadePatchCheck;
	bool             mHasMadeUpdateCheck;
	bool             mSaveOptionsInIdle;
	UpdateMessages   mCheckMessages;
}

class UpdateMessages
{
	static struct UpdateMessage
	{
		string message;
		string action;
		bool delegate(int) callback;
	}

	UpdateMessage[] messages;

	void addMessage(string msg, string action, bool delegate(int) callback)
	{
		synchronized(this)
			messages ~= UpdateMessage(msg, action, callback);
	}
	bool hasMessages() const
	{
		return messages.length > 0;
	}

	void showMessages()
	{
		synchronized(this)
		{
			foreach(m; messages)
				showInfoBar(m.message, m.action, m.callback);
			messages = null;
		}
	}
}

struct CompilerDirectories
{
	Compiler compiler;
	string InstallDir;
	string ExeSearchPath;
	string ImpSearchPath;
	string LibSearchPath;
	string DisasmCommand;

	string ExeSearchPath64;
	string LibSearchPath64;
	bool   overrideIni64 = true;
	string overrideLinker64;
	string overrideOptions64;
	string DisasmCommand64;

	string ExeSearchPath32coff;
	string LibSearchPath32coff;
	bool   overrideIni32coff = true;
	string overrideLinker32coff;
	string overrideOptions32coff;
	string DisasmCommand32coff;

	string detectedVersion;
	long   detectedDate;
	string detectedDmdBase; // for LDC: the DMD release it is based on, e.g. "2.113.0"

	string getCompilerVersionLabel(string instdir)
	{
		if (instdir.empty)
			return "no installation root folder specified";
		else if (detectCompilerVersion(instdir))
			return detectedVersion;
		else
			return "no compiler detected at given location";
	}

	// The version number of the compiler installation, such as "2.114.0", or null
	// if the compiler could not be found or its version determined.
	string getCompilerVersionTag(string instdir)
	{
		return detectCompilerVersion(instdir) ? extractVersionTag(detectedVersion) : null;
	}

	/**
	Extracts the version number from the first line of the compiler version banner:
	---
	"DMD32 D Compiler v2.114.0"           --> "2.114.0"
	"LDC - the LLVM D compiler (1.40.1):" --> "1.40.1"
	"gdc (GCC) 9.4.0 (D)"                 --> "9.4.0"
	---
	*/
	static string extractVersionTag(string line)
	{
		string tag;
		for(size_t i = 0; i < line.length; )
		{
			while(i < line.length && (line[i] == ' ' || line[i] == '\t'))
				i++;
			size_t start = i;
			while(i < line.length && line[i] != ' ' && line[i] != '\t')
				i++;
			string tok = line[start .. i];
			size_t d = 0;
			while(d < tok.length && !std.ascii.isDigit(tok[d]))
				d++;
			if(d == tok.length)
				continue; // no number in this word
			string ver = tok[d .. $];
			while(ver.length && (ver[$-1] == ')' || ver[$-1] == ']' || ver[$-1] == ':' ||
				ver[$-1] == ',' || ver[$-1] == '.' || ver[$-1] == '-'))
				ver = ver[0 .. $-1];
			if(ver.length < 2 || indexOf(ver, '.') < 0)
				continue; // "32" of "DMD32" is not a version
			tag = ver; // the last number that looks like a version wins
		}
		return tag;
	}

	bool detectCompilerVersion()
	{
		return detectCompilerVersion(InstallDir);
	}
	string getCompilerPath()
	{
		return getCompilerPath(InstallDir);
	}
	string getCompilerPath(string instdir)
	{
		if (instdir.empty)
			return null;
		string exe;
		if (compiler == Compiler.DMD)
		{
			exe = "windows\\bin\\dmd.exe";
		}
		else if (compiler == Compiler.LDC)
		{
			exe = "bin\\ldc2.exe";
		}
		else if (compiler == Compiler.GDC)
		{
			exe = "bin\\gdc.exe";
		}
		exe = normalizeDir(instdir) ~ exe;
		return exe;
	}

	bool detectCompilerVersion(string instdir)
	{
		string exe = getCompilerPath(instdir);
		try
		{
			if(std.file.exists(exe))
			{
				SysTime acctime, modtime;
				std.file.getTimes(exe, acctime, modtime);
				if (detectedDate == modtime.stdTime)
					return true; // uptodate

				// execute fails when linked with libcmt of VS2013, needs patch in std.process
				auto res = execute([exe, "--version"], null, ExecConfig.suppressConsole);
				if (res.status == 0)
				{
					auto lines = res.output.splitLines;
					if (lines.length > 0)
					{
						detectedVersion = lines[0];
						// LDC reports the DMD frontend it is based on in its second banner
						// line ("based on DMD v2.113.0 ..."), which is what the matching
						// dmdserver has to emulate.
						detectedDmdBase =
							compiler == Compiler.LDC ? extractDmdBaseVersion(res.output) : null;
						detectedDate = modtime.stdTime;
						return true;
					}
				}
			}
		}
		catch(Exception)
		{
		}
		detectedVersion = null;
		detectedDate = 0;
		detectedDmdBase = null;
		return false;
	}

	// The DMD frontend version this LDC installation is based on, as a float (e.g.
	// 2.113), or 0 if it can't be determined. Only LDC is meaningful here: it embeds
	// a specific DMD release, reported in its version banner. Returns 0 for other
	// compilers, which are not based on a separate DMD release.
	float getDmdBaseVersionFloat()
	{
		if (compiler != Compiler.LDC)
			return 0;
		if (!detectCompilerVersion(InstallDir) || detectedDmdBase is null)
			return 0;
		// reduce "2.113.0" to the major.minor "2.113" that the dmdserver versions use
		string base = detectedDmdBase;
		auto dot1 = base.indexOf('.');
		if (dot1 < 0)
			return 0;
		auto dot2 = base.indexOf('.', dot1 + 1);
		string mm = dot2 < 0 ? base : base[0 .. dot2];
		try
			return parse!float(mm) + 1e-5;
		catch (Exception)
			return 0;
	}

	// Extract the DMD version from an LDC version banner line such as
	// "  based on DMD v2.113.0 and LLVM 22.1.8", or null if there is none.
	private static string extractDmdBaseVersion(string output)
	{
		enum marker = "based on DMD v";
		auto pos = output.indexOf(marker);
		if (pos < 0)
			return null;
		string rest = output[pos + marker.length .. $];
		size_t end = 0;
		while (end < rest.length && (std.ascii.isDigit(rest[end]) || rest[end] == '.'))
			end++;
		string ver = rest[0 .. end];
		while (ver.length && ver[$-1] == '.')
			ver = ver[0 .. $-1];
		return ver.length >= 2 ? ver : null;
	}
}

enum enableShowMemUsage = false;

class GlobalOptions
{
	HKEY hConfigKey;
	HKEY hUserKey;
	wstring regConfigRoot; // the _Config hive
	wstring regUserRoot;

	CompilerDirectories DMD;
	CompilerDirectories GDC;
	CompilerDirectories LDC;
	string IncSearchPath;
	string JSNSearchPath;

	string UserTypesSpec;
	int[wstring] UserTypes;

	// evaluated once at startup
	string WindowsSdkDir;
	string WindowsSdkVersion;
	string UCRTSdkDir;
	string UCRTVersion;
	string DevEnvDir;
	string VSInstallDir;
	string VCInstallDir;
	string VCToolsInstallDir; // used by VS 2017
	string VisualDInstallDir;

	string excludeFileDeps; // files/paths to exclude from dependency monitoring
	bool timeBuilds;
	bool sortProjects = true;
	bool stopSolutionBuild;
	bool showUptodateFailure;
	bool demangleError = true;
	bool optlinkDeps = true;
	bool showMemUsage = false;
	bool echoCommands = false;
	bool autoOutlining;
	byte deleteFiles;  // 0: ask, -1: don't delete, 1: delete (obsolete)
	bool parseSource = true;
	bool showParseErrors = true;
	bool pasteIndent;
	bool fmtIndentCase = true;
	bool expandFromSemantics;
	bool expandFromBuffer;
	bool expandFromJSON;
	byte expandTrigger;
	bool showTypeInTooltip;
	bool showValueInTooltip;
	bool showSizeAndAlign;
	bool semanticHighlighting;
	bool semanticResolveFields;
	bool semanticGotoDef = true;
	bool useDParser;
	bool mixinAnalysis;
	bool UFCSExpansions;
	bool showParamStorage;
	bool logToOutputPane;
	byte analyzeAfterEdit;  // 0: edited file, 1: dependent files, 2: all edited files
	byte sortExpMode;       // 0: alphabetically, 1: by type, 2: by declaration and scope
	bool exactExpMatch;
	ubyte checkUpdatesVisualD; // CheckFrequency: 0: never, 1: daily, 2: weekly, 3: daily prereleases
	ubyte checkUpdatesDMD;
	ubyte checkUpdatesLDC;
	uint dmdServerMemThres;
	string baseInstallDir;
	string VDServerIID;
	string compileAndRunOpts;
	string compileAndDbgOpts;
	int compileAndDbgEngine;
	string dustmiteOpts;

	string[] coverageBuildDirs;
	string[] coverageExecutionDirs;

	string dubPath;
	string dubOptions;

	bool showCoverageMargin;
	bool ColorizeCoverage = true;
	bool ColorizeVersions = true;
	bool ColorizeReferences;
	bool lastColorizeCoverage;
	bool lastColorizeVersions;
	bool lastShowParseErrors;
	bool lastShowParamStorage;
	bool lastUseDParser;
	string lastInstallDirs;

	int vsVersion;
	bool isVS2017OrLater() { return vsVersion >= 15; }
	bool isVS2022OrLater() { return vsVersion >= 17; }
	bool usesUpdateSemanticModule() { return parseSource || showParseErrors || expandFromSemantics || showTypeInTooltip || semanticGotoDef; }
	bool usesQuickInfoTooltips() { return isVS2017OrLater(); }

	this()
	{
		DMD.compiler = Compiler.DMD;
		GDC.compiler = Compiler.GDC;
		LDC.compiler = Compiler.LDC;
	}

	bool getRegistryRoot()
	{
		if(hConfigKey)
			return true;

		BSTR bstrRoot;
		ILocalRegistry4 registry4 = queryService!(ILocalRegistry, ILocalRegistry4);
		if(registry4)
		{
			scope(exit) release(registry4);
			VSLOCALREGISTRYROOTHANDLE confHandle, userHandle;
			if(registry4.GetLocalRegistryRootEx(RegType_Configuration, &confHandle, &bstrRoot) == S_OK)
			{
				hConfigKey = cast(HKEY)cast(int)confHandle; // sign extend to pointer
				regConfigRoot = wdetachBSTR(bstrRoot);
				if(registry4.GetLocalRegistryRootEx(RegType_UserSettings, &userHandle, &bstrRoot) == S_OK)
				{
					hUserKey = cast(HKEY)cast(int)userHandle;
					regUserRoot = wdetachBSTR(bstrRoot);
				}
				else
				{
					regUserRoot = regConfigRoot;
					hUserKey = HKEY_CURRENT_USER;
				}
				return true;
			}
		}
		ILocalRegistry2 registry = queryService!(ILocalRegistry, ILocalRegistry2);
		if(registry)
		{
			scope(exit) release(registry);
			if(registry.GetLocalRegistryRoot(&bstrRoot) == S_OK)
			{
				regConfigRoot = wdetachBSTR(bstrRoot);
				hConfigKey = HKEY_LOCAL_MACHINE;

				regUserRoot = regConfigRoot;
				hUserKey = HKEY_CURRENT_USER;
				return true;
			}
		}
		return false;
	}

	void detectWindowsSDKDir()
	{
		if(WindowsSdkDir.empty)
		{
			scope RegKey keySdk = new RegKey(HKEY_LOCAL_MACHINE, "SOFTWARE\\Microsoft\\Windows Kits\\Installed Roots"w, false, true, RegHive.x86);
			WindowsSdkDir = toUTF8(keySdk.GetString("KitsRoot10"));
			if(!std.file.exists(buildPath(WindowsSdkDir, "Lib")))
				WindowsSdkDir = "";
		}
		void checkLegacySDK(wstring reg)
		{
			if(WindowsSdkDir.empty)
			{
				scope RegKey keySdk = new RegKey(HKEY_LOCAL_MACHINE, reg, false, true, RegHive.x86);
				WindowsSdkDir = toUTF8(keySdk.GetString("InstallationFolder"));
				if(!std.file.exists(buildPath(WindowsSdkDir, "Lib")))
					WindowsSdkDir = "";
			}
		}
		checkLegacySDK("SOFTWARE\\Microsoft\\Microsoft SDKs\\Windows\\v8.1A"w);
		checkLegacySDK("SOFTWARE\\Microsoft\\Microsoft SDKs\\Windows\\v8.1"w);
		checkLegacySDK("SOFTWARE\\Microsoft\\Microsoft SDKs\\Windows\\v8.0A"w);
		checkLegacySDK("SOFTWARE\\Microsoft\\Microsoft SDKs\\Windows\\v8.0"w);
		if(WindowsSdkDir.empty)
		{
			scope RegKey keySdk = new RegKey(HKEY_LOCAL_MACHINE, "SOFTWARE\\Microsoft\\Microsoft SDKs\\Windows"w, false, true, RegHive.x86);
			WindowsSdkDir = toUTF8(keySdk.GetString("CurrentInstallFolder"));
			if(!std.file.exists(buildPath(WindowsSdkDir, "Lib")))
				WindowsSdkDir = "";
		}
		checkLegacySDK("SOFTWARE\\Microsoft\\Microsoft SDKs\\Windows\\v7.1A"w);
		checkLegacySDK("SOFTWARE\\Microsoft\\Microsoft SDKs\\Windows\\v7.1"w);
		checkLegacySDK("SOFTWARE\\Microsoft\\Microsoft SDKs\\Windows\\v7.0A"w);
		checkLegacySDK("SOFTWARE\\Microsoft\\Microsoft SDKs\\Windows\\v7.0"w);

		if(WindowsSdkDir.empty)
			if(char* psdk = getenv("WindowsSdkDir"))
				WindowsSdkDir = fromMBSz(cast(immutable)psdk);
		if(!WindowsSdkDir.empty)
			WindowsSdkDir = normalizeDir(WindowsSdkDir);

		if(WindowsSdkVersion.empty)
		{
			if(char* pver = getenv("WindowsSdkVersion"))
				WindowsSdkVersion = normalizeVersion(fromMBSz(cast(immutable)pver));
			else if(!WindowsSdkDir.empty)
			{
				string rootsDir = normalizeDir(WindowsSdkDir) ~ "Lib\\";
				try
				{
					foreach(string f; dirEntries(rootsDir, "*", SpanMode.shallow, false))
						if(std.file.isDir(f) && f > WindowsSdkVersion)
						{
							string bname = baseName(f);
							if(!bname.empty && isDigit(bname[0]))
								if (std.file.exists(f ~ "\\um\\x64\\kernel32.lib"))
									WindowsSdkVersion = normalizeVersion(bname);
						}
				}
				catch(Exception)
				{
				}
			}
		}
	}

	void detectUCRT()
	{
		if(UCRTSdkDir.empty)
		{
			if(char* psdk = getenv("UniversalCRTSdkDir"))
				UCRTSdkDir = normalizeDir(fromMBSz(cast(immutable)psdk));
			else
			{
				scope RegKey keySdk = new RegKey(HKEY_LOCAL_MACHINE, "SOFTWARE\\Microsoft\\Windows Kits\\Installed Roots"w, false, true, RegHive.x86);
				UCRTSdkDir = normalizeDir(toUTF8(keySdk.GetString("KitsRoot10")));
			}
		}
		if(UCRTVersion.empty)
		{
			if(char* pver = getenv("UCRTVersion"))
				UCRTVersion = normalizeVersion(fromMBSz(cast(immutable)pver));
			else if(!UCRTSdkDir.empty)
			{
				string rootsDir = normalizeDir(UCRTSdkDir) ~ "Lib\\";
				try
				{
					foreach(string f; dirEntries(rootsDir, "*", SpanMode.shallow, false))
						if(std.file.isDir(f) && f > UCRTVersion)
						{
							string bname = baseName(f);
							if(!bname.empty && isDigit(bname[0]) && std.file.exists(f ~ "/ucrt/x64/libucrt.lib"))
								UCRTVersion = normalizeVersion(bname);
						}
				}
				catch(Exception)
				{
				}
			}
		}
	}

	void detectVSInstallDir()
	{
		if(char* pe = getenv("VSINSTALLDIR"))
			VSInstallDir = fromMBSz(cast(immutable)pe);
		else
		{
			scope RegKey keyVS = new RegKey(hConfigKey, regConfigRoot, false);
			VSInstallDir = toUTF8(keyVS.GetString("InstallDir"));
			// InstallDir is ../Common7/IDE/
			if (VSInstallDir.empty)
				VSInstallDir = DevEnvDir;
			VSInstallDir = normalizeDir(VSInstallDir);
			VSInstallDir = dirName(dirName(VSInstallDir));
		}
		VSInstallDir = normalizeDir(VSInstallDir);
	}

	bool detectVCToolsInstallDir(string baseDir)
	{
		string defverFile = baseDir ~ r"VC\Auxiliary\Build\Microsoft.VCToolsVersion.v142.default.txt"; // VS2019
		if (!std.file.exists(defverFile))
			defverFile = baseDir ~ r"VC\Auxiliary\Build\Microsoft.VCToolsVersion.default.txt";
		if (std.file.exists(defverFile))
		{
			// VS 2017
			try
			{
				string ver = strip(readUtf8(defverFile));
				VCInstallDir = baseDir ~ r"VC\";
				if (!ver.empty)
				{
					VCToolsInstallDir = VCInstallDir ~ r"Tools\MSVC\" ~ ver ~ r"\";
					return true;
				}
			}
			catch(Exception)
			{
			}
		}
		return false;
	}

	void detectVCInstallDir()
	{
		detectVCToolsInstallDir(VSInstallDir);
		if (VCInstallDir.empty)
		{
			if(char* pe = getenv("VCINSTALLDIR"))
				VCInstallDir = fromMBSz(cast(immutable)pe);
			else
			{
				scope RegKey keyVS = new RegKey(hConfigKey, regConfigRoot ~ "\\Setup\\VC", false);
				VCInstallDir = toUTF8(keyVS.GetString("ProductDir"));
			}
		}
		if (VCInstallDir.empty)
		{
			findVCInstallDirViaCOM(&detectVCToolsInstallDir);
		}
		if (!VCInstallDir.empty)
			VCInstallDir = normalizeDir(VCInstallDir);
	}

	string getVCDir(string sub, bool x64, bool expand = false)
	{
		string dir;
		if (!VCToolsInstallDir.empty)
		{
			dir = (expand ? VCToolsInstallDir : "$(VCTOOLSINSTALLDIR)");
			if (sub.startsWith("bin"))
				sub = (x64 ? "bin\\HostX86\\x64" : "bin\\HostX86\\x86") ~ sub[3 .. $];
			if (sub.startsWith("lib"))
				sub = (x64 ? "lib\\x64" : "lib\\x86") ~ sub[3 .. $];
		}
		else
		{
			dir = (expand ? VCInstallDir : "$(VCINSTALLDIR)");
			if (sub.startsWith("lib") && x64)
				sub = "lib\\amd64" ~ sub[3 .. $];
			else if (sub == "bin" && x64)
				sub = "bin\\amd64";
		}
		return dir ~ sub;
	}

	void detectDMDInstallDir()
	{
		scope RegKey keyVD = new RegKey(HKEY_LOCAL_MACHINE, "SOFTWARE\\VisualD", false, true, RegHive.x86);
		DMD.InstallDir = toUTF8(keyVD.GetString("DMDInstallDir"));
		if(DMD.InstallDir.empty)
		{
			scope RegKey keyDMD = new RegKey(HKEY_LOCAL_MACHINE, "SOFTWARE\\DMD", false, true, RegHive.x86);
			string dir = toUTF8(keyDMD.GetString("InstallationFolder"));
			if(!dir.empty)
				DMD.InstallDir = dir ~ "\\dmd2";
		}
	}

	void detectLDCInstallDir()
	{
		scope RegKey keyVD = new RegKey(HKEY_LOCAL_MACHINE, "SOFTWARE\\VisualD", false, true, RegHive.x86);
		LDC.InstallDir = toUTF8(keyVD.GetString("LDCInstallDir"));
	}

	void detectBaseInstallDir()
	{
		scope RegKey keyVD = new RegKey(HKEY_LOCAL_MACHINE, "SOFTWARE\\VisualD", false, true, RegHive.x86);
		baseInstallDir = toUTF8(keyVD.GetString("BaseInstallDir"));
		if(baseInstallDir.empty)
		{
			scope RegKey keyDMD = new RegKey(HKEY_LOCAL_MACHINE, "SOFTWARE\\DMD", false, true, RegHive.x86);
			baseInstallDir = toUTF8(keyDMD.GetString("InstallationFolder"));
		}
		if(baseInstallDir.empty)
			baseInstallDir = "c:\\D";
	}

	bool checkTemplateCache()
	{
		bool rc = true;
		try
		{
			if(!getRegistryRoot())
				return false;
			if (regUserRoot.toUpper.startsWith("SOFTWARE\\"w))
			{
				auto localpath = "$(LOCALAPPDATA)" ~ to!string(regUserRoot[8..$]);
				localpath = replaceGlobalMacros(localpath);
				if(isExistingDir(localpath))
				{
					string[] toRemove;
					foreach (string fname; dirEntries(localpath, SpanMode.shallow))
					{
						if (globMatch(baseName(fname), "NpdProjectTemplateCache*"))
						{
							auto content = cast(ubyte[])std.file.read(fname);
							if (find(content, cast(ubyte[])"\"Visual D\"").empty)
								toRemove ~= fname;
						}
					}
					foreach (string fname; toRemove)
						std.file.remove(fname);
				}
			}
		}
		catch(Exception e)
		{
			writeToBuildOutputPane(e.msg);
			rc = false;
		}

		return rc;
	}

	bool initFromRegistry(bool restoreDefaults = false)
	{
		bool rc = true;
		try
		{
			if(!getRegistryRoot())
				return false;

			vsVersion = cast(int) guessVSVersion(regConfigRoot);

			wstring dllPath = GetDLLName(g_hInst);
			VisualDInstallDir = dirName(toUTF8(dllPath));
			version(Win64) VisualDInstallDir = dirName(VisualDInstallDir); // installed in x64 sub folder
			VisualDInstallDir = normalizeDir(VisualDInstallDir);

			wstring idePath = GetDLLName(null);
			DevEnvDir = normalizeDir(dirName(toUTF8(idePath)));

			wstring defUserTypesSpec = "Object string wstring dstring ClassInfo\n" ~
			                           "hash_t ptrdiff_t size_t sizediff_t";
			// get defaults from global config
			scope RegKey keyToolOpts = new RegKey(hConfigKey, regConfigRoot ~ regPathToolsOptions, false);
			scope RegKey keyUserOpts = new RegKey(hUserKey, regUserRoot ~ regPathToolsOptions, false);
			if (restoreDefaults)
				keyUserOpts.Close(); // make it invalid to only restore defaults

			detectWindowsSDKDir();
			detectUCRT();
			detectVSInstallDir();
			detectVCInstallDir();
			detectDMDInstallDir();
			detectLDCInstallDir();
			detectBaseInstallDir();

			//UtilMessageBox("getVCDir = " ~ getVCDir("lib\\legacy_stdio_definitions.lib", true, true)
			//UtilMessageBox("VSInstallDir = "~VSInstallDir ~"\n" ~
			//               "VCInstallDir = "~VCInstallDir ~"\n" ~
			//               "VCToolsInstallDir = "~VCToolsInstallDir ~ "\n" ~
			//               "regConfig = " ~ to!string(regConfigRoot) ~ "\n" ~
			//               "regUser = " ~ to!string(regUserRoot)
			//               , MB_OK, "Visual D - init");

			wstring getWStringOpt(wstring tag, wstring def = null)
			{
				wstring ws = keyToolOpts.GetString(tag, def);
				return keyUserOpts.GetString(tag, ws);
			}
			string getStringOpt(wstring tag, wstring def = null)
			{
				return toUTF8(getWStringOpt(tag, def));
			}
			string getPathsOpt(wstring tag, string def = null)
			{
				return replaceSemiCrLf(toUTF8(getWStringOpt(tag, to!wstring(def))));
			}
			int getIntOpt(wstring tag, int def = 0)
			{
				int v = keyToolOpts.GetDWORD(tag, def);
				return keyUserOpts.GetDWORD(tag, v);
			}
			bool getBoolOpt(wstring tag, bool def = false)
			{
				return getIntOpt(tag, def ? 1 : 0) != 0;
			}

			ColorizeVersions    = getBoolOpt("ColorizeVersions", true);
			ColorizeReferences  = getBoolOpt("ColorizeReferences", false);
			ColorizeCoverage    = getBoolOpt("ColorizeCoverage", true);
			showCoverageMargin  = getBoolOpt("showCoverageMargin", false);
			timeBuilds          = getBoolOpt("timeBuilds", false);
			echoCommands        = getBoolOpt("echoCommands", false);
			sortProjects        = getBoolOpt("sortProjects", true);
			stopSolutionBuild   = getBoolOpt("stopSolutionBuild", false);
			showUptodateFailure = getBoolOpt("showUptodateFailure", false);
			demangleError       = getBoolOpt("demangleError", true);
			optlinkDeps         = getBoolOpt("optlinkDeps", true);
			excludeFileDeps     = getPathsOpt("excludeFileDeps");
			static if(enableShowMemUsage)
				showMemUsage    = getBoolOpt("showMemUsage", false);
			autoOutlining       = getBoolOpt("autoOutlining", true);
			deleteFiles         = cast(byte) getIntOpt("deleteFiles", 0);
			//parseSource         = getBoolOpt("parseSource", true);
			showParseErrors     = getBoolOpt("showParseErrors", true);
			showParamStorage    = getBoolOpt("showParamStorage", true);
			logToOutputPane     = getBoolOpt("logToOutputPane", false);
			expandFromSemantics = getBoolOpt("expandFromSemantics", true);
			//expandFromBuffer    = getBoolOpt("expandFromBuffer", true);
			expandFromJSON      = getBoolOpt("expandFromJSON", true);
			expandTrigger       = cast(byte) getIntOpt("expandTrigger", 0);
			showTypeInTooltip   = getBoolOpt("showTypeInTooltip2", true);  // changed default
			showValueInTooltip  = getBoolOpt("showValueInTooltip2", true); // changed default
			showSizeAndAlign    = getBoolOpt("showSizeAndAlign", true);
			semanticHighlighting  = getBoolOpt("semanticHighlighting", true);
			semanticResolveFields = getBoolOpt("semanticResolveFields2", true); // changed default
			//semanticGotoDef     = getBoolOpt("semanticGotoDef", true);
			pasteIndent         = getBoolOpt("pasteIndent", true);
			fmtIndentCase       = getBoolOpt("fmtIndentCase", true);

			useDParser          = getBoolOpt("useDParser3", false);
			mixinAnalysis       = getBoolOpt("mixinAnalysis", false);
			UFCSExpansions      = getBoolOpt("UFCSExpansions", true);
			analyzeAfterEdit    = getBoolOpt("analyzeAfterEdit", 1);
			sortExpMode         = getBoolOpt("sortExpMode", 0);
			exactExpMatch       = getBoolOpt("exactExpMatch", true);
			checkUpdatesVisualD = cast(ubyte) getIntOpt("checkUpdatesVisualD", CheckFrequency.Weekly);
			checkUpdatesDMD     = cast(ubyte) getIntOpt("checkUpdatesDMD", CheckFrequency.Weekly);
			checkUpdatesLDC     = cast(ubyte) getIntOpt("checkUpdatesLDC", CheckFrequency.Weekly);
			baseInstallDir      = getStringOpt("baseInstallDir", toUTF16(baseInstallDir));

			string getDefaultLibPathCOFF64()
			{
				string libpath = getVCDir("lib", true);
				string dir = replaceGlobalMacros(libpath);
				if(std.file.exists(dir ~ "\\legacy_stdio_definitions.lib"))
					libpath ~= "\n$(UCRTSdkDir)Lib\\$(UCRTVersion)\\ucrt\\x64";

				if(WindowsSdkDir.length)
				{
					if(std.file.exists(WindowsSdkDir ~ r"lib\" ~ WindowsSdkVersion ~ r"\um\x64\kernel32.lib")) // SDK 10.0
						libpath ~= "\n$(WindowsSdkDir)lib\\$(WindowsSdkVersion)\\um\\x64";
					else if(std.file.exists(WindowsSdkDir ~ r"lib\x64\kernel32.lib")) // SDK 7.1 or earlier
						libpath ~= "\n$(WindowsSdkDir)lib\\x64";
					else if(std.file.exists(WindowsSdkDir ~ r"Lib\win8\um\x64\kernel32.lib")) // SDK 8.0
						libpath ~= "\n$(WindowsSdkDir)Lib\\win8\\um\\x64";
					else if(std.file.exists(WindowsSdkDir ~ r"Lib\winv6.3\um\x64\kernel32.lib")) // SDK 8.1
						libpath ~= "\n$(WindowsSdkDir)Lib\\winv6.3\\um\\x64";
				}
				return libpath;
			}

			string getDefaultLibPathCOFF32()
			{
				string libpath = getVCDir("lib", false);
				string dir = replaceGlobalMacros(libpath);
				if(std.file.exists(dir ~ "\\legacy_stdio_definitions.lib"))
					libpath ~= "\n$(UCRTSdkDir)Lib\\$(UCRTVersion)\\ucrt\\x86";

				if(WindowsSdkDir.length)
				{
					if(std.file.exists(WindowsSdkDir ~ r"lib\" ~ WindowsSdkVersion ~ r"\um\x86\kernel32.lib")) // SDK 10.0
						libpath ~= "\n$(WindowsSdkDir)lib\\$(WindowsSdkVersion)\\um\\x86";
					else if(std.file.exists(WindowsSdkDir ~ r"lib\kernel32.lib")) // SDK 7.1 or earlier
						libpath ~= "\n$(WindowsSdkDir)lib";
					else if(std.file.exists(WindowsSdkDir ~ r"Lib\win8\um\x86\kernel32.lib")) // SDK 8.0
						libpath ~= "\n$(WindowsSdkDir)Lib\\win8\\um\\x86";
					else if(std.file.exists(WindowsSdkDir ~ r"Lib\winv6.3\um\x86\kernel32.lib")) // SDK 8.1
						libpath ~= "\n$(WindowsSdkDir)Lib\\winv6.3\\um\\x86";
				}
				return libpath;
			}

			string fixSdk10LibPath(string libsetting, bool x64)
			{
				// when switching from older SDK to Win 10, fix paths
				if (WindowsSdkVersion < "10")
					return libsetting;

				bool modified = false;
				string[] libs = tokenizeArgs(libsetting, true, false);
				foreach (ref lib; libs)
				{
					if (lib.indexOf("$(WindowsSdkDir)") >= 0)
					{
						string libpath = replaceGlobalMacros(lib);
						if (!std.file.exists(libpath ~ "kernel32.lib"))
						{
							lib = r"$(WindowsSdkDir)lib\$(WindowsSdkVersion)\um\" ~ (x64 ? "x64" : "x86");
							modified = true;
						}
					}
				}
				return join(libs, "\n");
			}

			// overwrite by user config
			void readCompilerOptions(string compiler)(ref CompilerDirectories opt)
			{
				enum bool dmd = compiler == "DMD";
				enum bool ldc = compiler == "LDC";
				enum string prefix = dmd ? "" : compiler ~ ".";
				if (auto dir = getStringOpt(compiler ~ "InstallDir"))
					opt.InstallDir = dir;

				opt.ExeSearchPath   = getPathsOpt(prefix ~ "ExeSearchPath", opt.ExeSearchPath);
				opt.LibSearchPath   = getPathsOpt(prefix ~ "LibSearchPath", opt.LibSearchPath);
				opt.ImpSearchPath   = getPathsOpt(prefix ~ "ImpSearchPath", opt.ImpSearchPath);
				opt.DisasmCommand   = getPathsOpt(prefix ~ "DisasmCommand", opt.DisasmCommand);
				opt.ExeSearchPath64 = getPathsOpt(prefix ~ "ExeSearchPath64", opt.ExeSearchPath64);
				opt.LibSearchPath64 = getPathsOpt(prefix ~ "LibSearchPath64", opt.LibSearchPath64);
				opt.DisasmCommand64 = getPathsOpt(prefix ~ "DisasmCommand64", opt.DisasmCommand64);

				if (ldc)
					opt.LibSearchPath = fixSdk10LibPath(opt.LibSearchPath, false);
				if (dmd || ldc)
					opt.LibSearchPath64 = fixSdk10LibPath(opt.LibSearchPath64, true);

				wstring linkPath = to!wstring(getVCDir("bin\\link.exe", false));
				opt.overrideIni64     = dmd; // getBoolOpt(prefix ~ "overrideIni64", dmd);
				opt.overrideLinker64  = getStringOpt(prefix ~ "overrideLinker64", dmd ? linkPath : "");
				opt.overrideOptions64 = getStringOpt(prefix ~ "overrideOptions64");

				if (dmd)
				{
					opt.ExeSearchPath32coff   = getPathsOpt(prefix ~ "ExeSearchPath32coff", opt.ExeSearchPath32coff);
					opt.LibSearchPath32coff   = getPathsOpt(prefix ~ "LibSearchPath32coff", opt.LibSearchPath32coff);
					opt.DisasmCommand32coff   = getPathsOpt(prefix ~ "DisasmCommand32coff", opt.DisasmCommand32coff);
					opt.overrideIni32coff     = true; // getBoolOpt(prefix ~ "overrideIni32coff", true);
					opt.overrideLinker32coff  = getStringOpt(prefix ~ "overrideLinker32coff", linkPath);
					opt.overrideOptions32coff = getStringOpt(prefix ~ "overrideOptions32coff");

					opt.LibSearchPath32coff = fixSdk10LibPath(opt.LibSearchPath32coff, false);
				}
			}
			// put dmd bin folder at the end to avoid trouble with link.exe (dmd does not need search path)
			// $(WindowsSdkDir)\bin needed for rc.exe
			// $(VCInstallDir)\bin needed to compile C + link.exe + DLLs
			// $(VSINSTALLDIR)\Common7\IDE needed for some VS versions for cv2pdb
			string sdkBinDir = "$(WindowsSdkDir)bin";
			if (std.file.exists(WindowsSdkDir ~ "bin\\x86\\rc.exe")) // path changed with Windows 8 SDK
				sdkBinDir ~= "\\x86";
			DMD.ExeSearchPath       = getVCDir("bin", false) ~ r";$(VSINSTALLDIR)Common7\IDE;" ~ sdkBinDir ~ ";$(DMDInstallDir)windows\\bin";
			DMD.ExeSearchPath64     = DMD.ExeSearchPath;
			DMD.ExeSearchPath32coff = DMD.ExeSearchPath;
			GDC.ExeSearchPath       = r"$(GDCInstallDir)bin;$(VSINSTALLDIR)Common7\IDE;" ~ sdkBinDir;
			GDC.ExeSearchPath64     = GDC.ExeSearchPath;
			// LDC can call the linker itself, tracking only works if ldc2.exe and link.exe have the same architecture
			bool ldcX64 = true;
			LDC.ExeSearchPath       = r"$(LDCInstallDir)bin;" ~ getVCDir("bin", ldcX64) ~ r";$(VSINSTALLDIR)Common7\IDE;" ~ sdkBinDir;
			LDC.ExeSearchPath64     = r"$(LDCInstallDir)bin;" ~ getVCDir("bin", ldcX64) ~ r";$(VSINSTALLDIR)Common7\IDE;" ~ sdkBinDir;

			DMD.LibSearchPath64     = getDefaultLibPathCOFF64();
			LDC.LibSearchPath64     = DMD.LibSearchPath64;
			DMD.LibSearchPath32coff = getDefaultLibPathCOFF32();
			LDC.LibSearchPath       = DMD.LibSearchPath32coff;

			DMD.DisasmCommand       = `"obj2asm" -x "$(InputPath)" >"$(TargetPath)"`;
			DMD.DisasmCommand64     = `"` ~ getVCDir("bin\\dumpbin", true)  ~ `" /disasm:nobytes "$(InputPath)" >"$(TargetPath)"`;
			DMD.DisasmCommand32coff = `"` ~ getVCDir("bin\\dumpbin", false) ~ `" /disasm:nobytes "$(InputPath)" >"$(TargetPath)"`;

			GDC.DisasmCommand   = DMD.DisasmCommand32coff;
			LDC.DisasmCommand   = DMD.DisasmCommand32coff;
			GDC.DisasmCommand64 = DMD.DisasmCommand64;
			LDC.DisasmCommand64 = DMD.DisasmCommand64;

			readCompilerOptions!"DMD"(DMD);
			readCompilerOptions!"GDC"(GDC);
			readCompilerOptions!"LDC"(LDC);

			JSNSearchPath     = getPathsOpt("JSNSearchPath");
			IncSearchPath     = getStringOpt("IncSearchPath", r"$(WindowsSdkDir)include;"w ~ to!wstring(getVCDir("include", false)));
			VDServerIID       = getStringOpt("VDServerIID");
			compileAndRunOpts = getStringOpt("compileAndRunOpts", "-unittest");
			compileAndDbgOpts = getStringOpt("compileAndDbgOpts", "-g");
			compileAndDbgEngine = getIntOpt("compileAndDbgEngine", 0);
			dustmiteOpts      = getStringOpt("dustmiteOpts", "--strip-comments --split *.bat:lines");

			dubPath           = getStringOpt("dubPath", "dub");
			dubOptions        = getStringOpt("dubOptions", "");

			string execDirs   = getStringOpt("coverageExecutionDirs", "");
			coverageExecutionDirs = split(execDirs, ";");
			string buildDirs  = getStringOpt("coverageBuildDirs", "");
			coverageBuildDirs = split(buildDirs, ";");

			UserTypesSpec     = getStringOpt("UserTypesSpec", defUserTypesSpec);
			UserTypes = parseUserTypes(UserTypesSpec);

			lastInstallDirs      = DMD.InstallDir ~ ";" ~ GDC.InstallDir ~ ";" ~ LDC.InstallDir;
			lastColorizeCoverage = ColorizeCoverage;
			lastColorizeVersions = ColorizeVersions;
			lastUseDParser       = useDParser;
			lastShowParseErrors  = showParseErrors;
			lastShowParamStorage = showParamStorage;

			updateDefaultColors();

			setVDServerLogging(logToOutputPane);
			if(VDServerIID.length > 0)
				gServerClassFactory_iid = uuid(VDServerIID);
			else
				updateVDServer();

			CHierNode.setContainerIsSorted(sortProjects);
		}
		catch(Exception e)
		{
			writeToBuildOutputPane(e.msg);
			rc = false;
		}

		return rc;
	}

	void updateVDServer()
	{
		if(useDParser)
			gServerClassFactory_iid = DParserClassFactory_iid;
		else
			gServerClassFactory_iid = DMDServerClassFactory_iid;
	}

	// The "Fast Up To Date Check" of the VC project system only compares file timestamps, so it
	// cannot notice a compiler install directory having changed in the registry. Updating the
	// stamp file that dcompile.targets registers as UpToDateCheckInput for that compiler makes
	// Visual Studio run msbuild, which detects the changed compiler through the compiler stamped
	// into the compile tlog (see dbuild/CompileD.cs). msbuild rewrites the stamp with the
	// timestamp of the compiler executable, so it doesn't stay newer than the build outputs.
	void writeCompilerSettingsStamp(string compiler, string installDir)
	{
		string dir = getEnvVar("LOCALAPPDATA");
		while(dir.length && (dir[$-1] == '\\' || dir[$-1] == '/'))
			dir = dir[0..$-1];
		if(dir.length == 0)
			return;
		string path = dir ~ r"\VisualD\compiler_" ~ compiler ~ ".stamp";
		try
		{
			mkdirRecurse(dirName(path));
			std.file.write(path, compiler ~ "=" ~ installDir ~ "\r\n");
		}
		catch(Exception e)
		{
			writeToBuildOutputPane("Visual D: cannot write " ~ path ~ ": " ~ e.msg ~ "\n");
		}
	}

	bool saveToRegistry()
	{
		if(!getRegistryRoot())
			return false;

		try
		{
			scope RegKey keyToolOpts = new RegKey(hUserKey, regUserRoot ~ regPathToolsOptions);
			keyToolOpts.Set("DMDInstallDir",     toUTF16(DMD.InstallDir));
			keyToolOpts.Set("GDCInstallDir",     toUTF16(GDC.InstallDir));
			keyToolOpts.Set("LDCInstallDir",     toUTF16(LDC.InstallDir));
			keyToolOpts.Set("ExeSearchPath",     toUTF16(DMD.ExeSearchPath));
			keyToolOpts.Set("LibSearchPath",     toUTF16(DMD.LibSearchPath));
			keyToolOpts.Set("ImpSearchPath",     toUTF16(DMD.ImpSearchPath));
			keyToolOpts.Set("DisasmCommand",     toUTF16(DMD.DisasmCommand));
			keyToolOpts.Set("GDC.ExeSearchPath", toUTF16(GDC.ExeSearchPath));
			keyToolOpts.Set("GDC.LibSearchPath", toUTF16(GDC.LibSearchPath));
			keyToolOpts.Set("GDC.ImpSearchPath", toUTF16(GDC.ImpSearchPath));
			keyToolOpts.Set("GDC.DisasmCommand", toUTF16(GDC.DisasmCommand));
			keyToolOpts.Set("LDC.ExeSearchPath", toUTF16(LDC.ExeSearchPath));
			keyToolOpts.Set("LDC.LibSearchPath", toUTF16(LDC.LibSearchPath));
			keyToolOpts.Set("LDC.ImpSearchPath", toUTF16(LDC.ImpSearchPath));
			keyToolOpts.Set("LDC.DisasmCommand", toUTF16(LDC.DisasmCommand));
			keyToolOpts.Set("JSNSearchPath",     toUTF16(JSNSearchPath));
			keyToolOpts.Set("IncSearchPath",     toUTF16(IncSearchPath));
			keyToolOpts.Set("UserTypesSpec",     toUTF16(UserTypesSpec));

			keyToolOpts.Set("ExeSearchPath64",     toUTF16(DMD.ExeSearchPath64));
			keyToolOpts.Set("LibSearchPath64",     toUTF16(DMD.LibSearchPath64));
			keyToolOpts.Set("DisasmCommand64",     toUTF16(DMD.DisasmCommand64));
			//keyToolOpts.Set("overrideIni64",       DMD.overrideIni64);
			keyToolOpts.Set("overrideLinker64",    toUTF16(DMD.overrideLinker64));
			keyToolOpts.Set("overrideOptions64",   toUTF16(DMD.overrideOptions64));

			keyToolOpts.Set("ExeSearchPath32coff",     toUTF16(DMD.ExeSearchPath32coff));
			keyToolOpts.Set("LibSearchPath32coff",     toUTF16(DMD.LibSearchPath32coff));
			keyToolOpts.Set("DisasmCommand32coff",     toUTF16(DMD.DisasmCommand32coff));
			//keyToolOpts.Set("overrideIni32coff",       DMD.overrideIni32coff);
			keyToolOpts.Set("overrideLinker32coff",    toUTF16(DMD.overrideLinker32coff));
			keyToolOpts.Set("overrideOptions32coff",   toUTF16(DMD.overrideOptions32coff));

			keyToolOpts.Set("GDC.ExeSearchPath64", toUTF16(GDC.ExeSearchPath64));
			keyToolOpts.Set("GDC.LibSearchPath64", toUTF16(GDC.LibSearchPath64));
			keyToolOpts.Set("GDC.DisasmCommand64", toUTF16(GDC.DisasmCommand64));
			keyToolOpts.Set("LDC.ExeSearchPath64", toUTF16(LDC.ExeSearchPath64));
			keyToolOpts.Set("LDC.LibSearchPath64", toUTF16(LDC.LibSearchPath64));
			keyToolOpts.Set("LDC.DisasmCommand64", toUTF16(LDC.DisasmCommand64));

			keyToolOpts.Set("ColorizeVersions",    ColorizeVersions);
			keyToolOpts.Set("ColorizeReferences",  ColorizeReferences);
			keyToolOpts.Set("ColorizeCoverage",    ColorizeCoverage);
			keyToolOpts.Set("showCoverageMargin",  showCoverageMargin);
			keyToolOpts.Set("excludeFileDeps",     toUTF16(excludeFileDeps));
			keyToolOpts.Set("timeBuilds",          timeBuilds);
			keyToolOpts.Set("echoCommands",        echoCommands);
			keyToolOpts.Set("sortProjects",        sortProjects);
			keyToolOpts.Set("stopSolutionBuild",   stopSolutionBuild);
			keyToolOpts.Set("showUptodateFailure", showUptodateFailure);
			keyToolOpts.Set("demangleError",       demangleError);
			keyToolOpts.Set("optlinkDeps",         optlinkDeps);
			keyToolOpts.Set("showMemUsage",        showMemUsage);
			keyToolOpts.Set("autoOutlining",       autoOutlining);
			keyToolOpts.Set("deleteFiles",         deleteFiles);
			//keyToolOpts.Set("parseSource",         parseSource);
			keyToolOpts.Set("showParseErrors",     showParseErrors);
			keyToolOpts.Set("showParamStorage",    showParamStorage);
			keyToolOpts.Set("logToOutputPane",     logToOutputPane);
			keyToolOpts.Set("expandFromSemantics", expandFromSemantics);
			//keyToolOpts.Set("expandFromBuffer",    expandFromBuffer);
			keyToolOpts.Set("expandFromJSON",      expandFromJSON);
			keyToolOpts.Set("expandTrigger",       expandTrigger);
			keyToolOpts.Set("showTypeInTooltip2",  showTypeInTooltip);
			keyToolOpts.Set("showValueInTooltip2", showValueInTooltip);
			keyToolOpts.Set("showSizeAndAlign",    showSizeAndAlign);
			keyToolOpts.Set("semanticHighlighting",  semanticHighlighting);
			keyToolOpts.Set("semanticResolveFields2", semanticResolveFields);
			//keyToolOpts.Set("semanticGotoDef",     semanticGotoDef);
			keyToolOpts.Set("useDParser3",         useDParser);
			keyToolOpts.Set("mixinAnalysis",       mixinAnalysis);
			keyToolOpts.Set("UFCSExpansions",      UFCSExpansions);
			keyToolOpts.Set("sortExpMode",         sortExpMode);
			keyToolOpts.Set("analyzeAfterEdit",    analyzeAfterEdit);
			keyToolOpts.Set("exactExpMatch",       exactExpMatch);
			keyToolOpts.Set("pasteIndent",         pasteIndent);
			keyToolOpts.Set("fmtIndentCase",       fmtIndentCase);
			keyToolOpts.Set("compileAndRunOpts",   toUTF16(compileAndRunOpts));
			keyToolOpts.Set("compileAndDbgOpts",   toUTF16(compileAndDbgOpts));
			keyToolOpts.Set("compileAndDbgEngine", compileAndDbgEngine);
			keyToolOpts.Set("dustmiteOpts",        toUTF16(dustmiteOpts));

			keyToolOpts.Set("checkUpdatesVisualD", checkUpdatesVisualD);
			keyToolOpts.Set("checkUpdatesDMD",     checkUpdatesDMD);
			keyToolOpts.Set("checkUpdatesLDC",     checkUpdatesLDC);
			keyToolOpts.Set("baseInstallDir",      toUTF16(baseInstallDir));

			keyToolOpts.Set("coverageExecutionDirs", toUTF16(join(coverageExecutionDirs, ";")));
			keyToolOpts.Set("coverageBuildDirs",   toUTF16(join(coverageBuildDirs, ";")));

			keyToolOpts.Set("dubPath",             toUTF16(dubPath));
			keyToolOpts.Set("dubOptions",          toUTF16(dubOptions));

			// also save to HKCR for msbuild in VS2017
			if (isVS2017OrLater())
			{
				auto ver = to!wstring(vsVersion);
				wstring key = r"SOFTWARE\Visual D\dbuild\"w ~ ver ~ ".0"w;
				scope RegKey keyBuildOpts = new RegKey(HKEY_CURRENT_USER, key);
				keyBuildOpts.Set("DMDInstallDir",     toUTF16(DMD.InstallDir));
				keyBuildOpts.Set("GDCInstallDir",     toUTF16(GDC.InstallDir));
				keyBuildOpts.Set("LDCInstallDir",     toUTF16(LDC.InstallDir));
				keyBuildOpts.Set("demangleError",     demangleError);
			}

			CHierNode.setContainerIsSorted(sortProjects);
		}
		catch(Exception e)
		{
			writeToBuildOutputPane(e.msg);
			return false;
		}

		bool updateColorizer = false;
		int[wstring] types = parseUserTypes(UserTypesSpec);
		if(types != UserTypes)
		{
			UserTypes = types;
			updateColorizer = true;
		}
		if(lastColorizeVersions != ColorizeVersions)
		{
			lastColorizeVersions = ColorizeVersions;
			updateColorizer = true;
		}
		if(lastColorizeCoverage != ColorizeCoverage)
		{
			lastColorizeCoverage = ColorizeCoverage;
			updateColorizer = true;
		}
		string installDirs = DMD.InstallDir ~ ";" ~ GDC.InstallDir ~ ";" ~ LDC.InstallDir;
		if(lastInstallDirs != installDirs)
		{
			string[] oldDirs = split(lastInstallDirs, ";");
			string[] newDirs = split(installDirs, ";");
			lastInstallDirs = installDirs;
			updateColorizer = true;
			foreach(i, id; compilerIds) // dmd, gdc, ldc, in the order of installDirs
				if(i < oldDirs.length && i < newDirs.length && oldDirs[i] != newDirs[i])
					writeCompilerSettingsStamp(id, newDirs[i]);
		}
		if (lastShowParseErrors != showParseErrors)
		{
			lastShowParseErrors = showParseErrors;
			updateColorizer = true;
		}
		if (lastShowParamStorage != showParamStorage)
		{
			lastShowParamStorage = showParamStorage;
			if(auto svc = Package.s_instance.mLangsvc)
				svc.RestartParser();
		}
		else if(updateColorizer)
			if(auto svc = Package.s_instance.mLangsvc)
				svc.UpdateColorizer(true);

		setVDServerLogging(logToOutputPane);
		if(lastUseDParser != useDParser)
		{
			updateVDServer();
			lastUseDParser = useDParser;
			VDServerClient.restartServer = true;
		}
		else if(!expandFromSemantics)
			Package.GetLanguageService().ClearSemanticProject();

		Package.scheduleUpdateLibrary();
		return true;
	}

	void addReplacements(ref string[string] replacements)
	{
		replacements["DMDINSTALLDIR"] = normalizeDir(DMD.InstallDir);
		replacements["GDCINSTALLDIR"] = normalizeDir(GDC.InstallDir);
		replacements["LDCINSTALLDIR"] = normalizeDir(LDC.InstallDir);
		replacements["WINDOWSSDKDIR"] = WindowsSdkDir;
		replacements["WINDOWSSDKVERSION"] = WindowsSdkVersion;
		replacements["UCRTSDKDIR"] = UCRTSdkDir;         // legacy
		replacements["UNIVERSALCRTSDKDIR"] = UCRTSdkDir; // variable name used by MS
		replacements["UCRTVERSION"] = UCRTVersion;
		replacements["DEVENVDIR"] = DevEnvDir;
		replacements["VCINSTALLDIR"] = VCInstallDir;
		replacements["VCTOOLSINSTALLDIR"] = VCToolsInstallDir;
		replacements["VSINSTALLDIR"] = VSInstallDir;
		replacements["VISUALDINSTALLDIR"] = VisualDInstallDir;
	}

	string replaceGlobalMacros(string s)
	{
		if(s.indexOf('$') < 0)
			return s;

		string[string] replacements;
		addReplacements(replacements);
		return replaceMacros(s, replacements);
	}

	string findInPath(string exe)
	{
		string searchpaths = replaceGlobalMacros(DMD.ExeSearchPath);
		string[] paths = tokenizeArgs(searchpaths, true, false);
		if(char* p = getenv("PATH"))
			paths ~= tokenizeArgs(fromMBSz(cast(immutable)p), true, false);

		foreach(path; paths)
		{
			path = unquoteArgument(path);
			path = normalizeDir(path);
			if(std.file.exists(path ~ exe))
				return path;
		}
		return null;
	}

	string findDmdBinDir(string dmdpath = null)
	{
		if(dmdpath.length && std.file.exists(dmdpath))
			return normalizeDir(dirName(dmdpath));

		string installdir = normalizeDir(DMD.InstallDir);
		string bindir = installdir ~ "windows\\bin\\";
		if(std.file.exists(bindir ~ "dmd.exe"))
			return bindir;

		string dmd = findInPath("dmd.exe");
		return empty(dmd) ? null : dirName(dmd);
	}

	string findScIni(string workdir, string dmdpath, bool optlink)
	{
		string inifile;
		if(workdir.length)
			inifile = buildPath(workdir, "sc.ini");

		if(inifile.empty || !std.file.exists(inifile))
		{
			inifile = null;
			if(auto home = getenv("HOME"))
				inifile = buildPath(fromMBSz(cast(immutable)home), "sc.ini");
		}
		if(inifile.empty || !std.file.exists(inifile))
		{
			inifile = null;
			string dmddir = findDmdBinDir(dmdpath);
			if(!dmddir.empty)
			{
				if(optlink)
					dmddir = dmddir; // TODO: in case link is elsewhere it uses a different sc.ini
				inifile = buildPath(dmddir, "sc.ini");
			}
		}
		if(inifile.empty || !std.file.exists(inifile))
			inifile = null;
		return inifile;
	}

	string getLinkerPath(bool x64, bool mscoff, string workdir, string dmdpath, string *libs = null, string* options = null)
	{
		string path = "link.exe";
		string inifile = findScIni(workdir, dmdpath, false);
		if(!inifile.empty)
		{
			string[string] env = [ "@P" : dirName(inifile) ];
			addReplacements(env);
			string[string][string] ini = parseIni(inifile, false);

			if(auto pEnv = "Environment" in ini)
				env = expandIniSectionEnvironment((*pEnv)[""], env);

			string envArch = x64 ? "Environment64" :
				mscoff && Package.s_instance.getInstalledVersionFloat(CheckProduct.DMD) < 2.110 ? "Environment32mscoff" : "Environment32";
			if(auto pEnv = envArch in ini)
				env = expandIniSectionEnvironment((*pEnv)[""], env);

			if(string* pLink = "LINKCMD" in env)
				path = *pLink;
			if(x64)
				if(string* pLink = "LINKCMD64" in env)
					path = *pLink;

			if(options)
			{
				if(x64 && DMD.overrideIni64)
					*options = DMD.overrideOptions64;
				else if(!x64 && mscoff && DMD.overrideIni32coff)
					*options = DMD.overrideOptions32coff;
				else if(string* pFlags = "DFLAGS" in env)
					*options = *pFlags;
			}
			if(libs)
				if(string* pLibs = "LIB" in env)
					*libs = *pLibs;
		}
		if(x64)
		{
			if(DMD.overrideIni64)
				path = DMD.overrideLinker64;
		}
		else if(mscoff)
		{
			if(DMD.overrideIni32coff)
				path = DMD.overrideLinker32coff;
		}
		return path;
	}

	static string[] getOptionImportPaths(string[] args, string workdir)
	{
		string[] imports;
		args = expandResponseFiles(args, workdir);
		foreach(arg; args)
		{
			arg = unquoteArgument(arg);
			if(arg.startsWith("-I"))
				imports ~= removeDotDotPath(normalizeDir(arg[2..$]));
		}
		return imports;
	}

	string[] getIniImportPaths()
	{
		string[] imports;
		string bindir = findDmdBinDir();
		string inifile = bindir ~ "sc.ini";
		if(std.file.exists(inifile))
		{
			string[string][string] ini = parseIni(inifile, false);
			if(auto pEnv = "Environment" in ini)
				if(string* pFlags = "DFLAGS" in *pEnv)
				{
					string opts = replace(*pFlags, "%@P%", bindir);
					imports ~= getOptionImportPaths(tokenizeArgs(opts), bindir);
				}
		}
		return imports;
	}

	string[] getLDCImportPaths()
	{
		string[] imports;
		string conffile = buildPath(LDC.InstallDir, "etc/ldc2.conf");
		if(std.file.exists(conffile))
		{
			string bindir = buildPath(LDC.InstallDir, "bin");
			void parse(string file)
			{
				try
				{
					import stdext.libconfig;
					Setting[] settings = parseConfigFile(file);
					foreach(set; settings)
					{
						if(set.name == "default" && set.type == Setting.Type.group)
						{
							auto group = cast(GroupSetting)set;
							foreach(sw; group.children)
							{
								if ((sw.name == "switches" || sw.name == "post-switches") && sw.type == Setting.Type.array)
								{
									auto arr = cast(ArraySetting)sw;
									foreach(a; arr.vals())
									{
										string opts = replace(a, "%%ldcbinarypath%%", bindir);
										imports ~= getOptionImportPaths([opts], bindir); // assume single argument that might contain spaces
									}
								}
							}
						}
					}
				}
				catch(Exception e)
				{
					string msg = e.msg;
					file = file;
				}
			}
			if (std.file.isDir(conffile))
			{
				foreach (string file; dirEntries(conffile, SpanMode.shallow))
					parse(file);
			}
			else
				parse(conffile);
		}
		return imports;
	}

	string[] getImportPaths(int compiler)
	{
		string[] imports;
		string searchpaths;
		if (compiler == Compiler.LDC)
		{
			imports = getLDCImportPaths();
			searchpaths = replaceGlobalMacros(LDC.ImpSearchPath);
		}
		else
		{
			imports = getIniImportPaths();
			searchpaths = replaceGlobalMacros(DMD.ImpSearchPath);
		}
		string[] args = tokenizeArgs(searchpaths);
		foreach(arg; args)
			imports ~= removeDotDotPath(normalizeDir(unquoteArgument(arg)));

		return imports;
	}

	unittest
	{
		auto opts = new GlobalOptions;
		opts.LDC.InstallDir = r"c:\D\ldc2-1.43.0-beta1-windows-multilib";
		string[] imports;
		imports = opts.getLDCImportPaths();
		imports = opts.getIniImportPaths();
	}

	string[] getJSONPaths()
	{
		string[] jsonpaths;
		string searchpaths = JSNSearchPath;
		if(searchpaths.strip.length == 0)
			searchpaths = "\"$(APPDATA)\\VisualD\\json\\\""; // where the browse information is generated
		searchpaths = replaceGlobalMacros(searchpaths);
		string[] args = tokenizeArgs(searchpaths);
		foreach(arg; args)
			jsonpaths ~= normalizeDir(unquoteArgument(arg));
		return jsonpaths;
	}

	string[] getJSONFiles(scope const string[] tags)
	{
		string[] jsonpaths = getJSONPaths();

		string[] jsonfiles;
		foreach(path; jsonpaths)
		{
			if(isExistingDir(path))
				foreach (string name; dirEntries(path, SpanMode.shallow))
					if (globMatch(baseName(name), "*.json") && isCurrentBrowseInfoFile(name, tags))
						addunique(jsonfiles, name);
		}
		return jsonfiles;
	}

	// The names of the browse information files generated by the compiler for the
	// runtime libraries. They depend on the compiler version, so the compiler and
	// its version are part of the file name, such as "phobos-dmd-2.114.0.json".
	static const string[] browseInfoLibs = [ "druntime", "phobos1", "phobos" ];
	static const string[] compilerIds = [ "dmd", "gdc", "ldc" ];

	CompilerDirectories* compilerDirectories(Compiler compiler)
	{
		switch(compiler)
		{
			case Compiler.GDC: return &GDC;
			case Compiler.LDC: return &LDC;
			default: return &DMD;
		}
	}

	static string compilerId(Compiler compiler)
	{
		switch(compiler)
		{
			case Compiler.GDC: return "gdc";
			case Compiler.LDC: return "ldc";
			default: return "dmd";
		}
	}

	// Identifies the browse information of a compiler installation, such as "dmd-2.114.0".
	string getBrowseInfoTag(Compiler compiler)
	{
		CompilerDirectories* dirs = compilerDirectories(compiler);
		string ver = dirs.getCompilerVersionTag(dirs.InstallDir);
		return ver.length ? compilerId(compiler) ~ '-' ~ ver : null;
	}

	// The browse information identifications of the given compilers.
	string[] browseInfoTags(Compiler[] compilers)
	{
		string[] tags;
		foreach(compiler; compilers)
			if(string tag = getBrowseInfoTag(compiler))
				addunique(tags, tag);
		return tags;
	}

	static string browseInfoFilename(string lib, string tag)
	{
		return lib ~ '-' ~ tag ~ ".json";
	}

	/**
	Recognizes the browse information files generated for the runtime libraries.
	Params:
		filename = file name without directory
		lib = out: "phobos", "phobos1" or "druntime"
		tag = out: compiler identification such as "dmd-2.114.0"; null for the
			version-less files written by earlier versions of Visual D
	Returns: the file is one of the runtime browse information files
	*/
	static bool isBrowseInfoFile(string filename, out string lib, out string tag)
	{
		lib = tag = null;
		if(!filename.endsWith(".json"))
			return false;
		string name = filename[0 .. $-5];
		foreach(libName; browseInfoLibs)
		{
			if(name.length == libName.length)
				return name == libName; // a version-less file of that library
			string prefix = libName ~ '-';
			if(!name.startsWith(prefix))
				continue;
			string t = name[prefix.length .. $];
			foreach(id; compilerIds)
				if(t.length > id.length + 1 && t.startsWith(id ~ '-'))
				{
					lib = libName;
					tag = t;
					return true;
				}
		}
		return false;
	}

	// Browse information of the runtime libraries is only loaded if it matches the
	// version of one of the compilers used by the projects of the solution.
	bool isCurrentBrowseInfoFile(string filename, scope const string[] tags)
	{
		string lib, tag;
		if(!isBrowseInfoFile(baseName(filename), lib, tag))
			return true; // not generated for a runtime library
		if(!tags.length)
			return true; // the compiler version is unknown, load any browse information
		if(!tag.length)
			return false; // written for an unknown compiler version
		return canFind(tags, tag);
	}

	string[] getDepsExcludePaths()
	{
		string[] exclpaths;
		string paths = replaceGlobalMacros(excludeFileDeps);
		string[] args = tokenizeArgs(paths);
		foreach(arg; args)
			if (!arg.empty)
				exclpaths ~= normalizePath(unquoteArgument(arg));
		return exclpaths;
	}

	void logSettingsTree(IVsProfileSettingsTree settingsTree)
	{
		logIndent(1); scope(exit) logIndent(-1);
		BSTR bname;
		string name, desc, cat, regname, nameForId, fullPath, pkg;
		if(SUCCEEDED(settingsTree.GetDisplayName(&bname)))
			name = detachBSTR(bname);
		if(SUCCEEDED(settingsTree.GetDescription(&bname)))
			desc = detachBSTR(bname);
		if(SUCCEEDED(settingsTree.GetCategory(&bname)))
			cat = detachBSTR(bname);
		if(SUCCEEDED(settingsTree.GetRegisteredName(&bname)))
			regname = detachBSTR(bname);
		if(SUCCEEDED(settingsTree.GetNameForID(&bname)))
			nameForId = detachBSTR(bname);
		if(SUCCEEDED(settingsTree.GetFullPath(&bname)))
			fullPath = detachBSTR(bname);
		if(SUCCEEDED(settingsTree.GetPackage(&bname)))
			pkg = detachBSTR(bname);
		logCall("Name: " ~ name ~ ", Desc: " ~ desc ~ ", Cat: " ~ cat ~ ", regname: " ~ regname, ", nameForId: " ~ nameForId ~ ", fullpath: " ~ fullPath ~ ", pkg: " ~ pkg);

		int count;
		if(SUCCEEDED(settingsTree.GetChildCount(&count)))
			for(int i = 0; i < count; i++)
			{
				IVsProfileSettingsTree child;
				if(SUCCEEDED(settingsTree.GetChild(i, &child)))
				{
					scope(exit) release(child);
					logSettingsTree(child);
				}
			}
	}

	version(none)
	string[] getVCLibraryPaths()
	{
		IVsProfileDataManager pdm = queryService!(SVsProfileDataManager,IVsProfileDataManager)();
		if(!pdm)
			return null;
		scope(exit) release(pdm);

		IVsProfileSettingsTree settingsTree;
		HRESULT hr = pdm.GetSettingsForExport(&settingsTree);
		if(SUCCEEDED(hr))
		{
			scope(exit) release(settingsTree);
			logSettingsTree(settingsTree);
		}
		//pdm.ShowProfilesUI();
		return null;
	}

	// The folder the browse information of the runtime libraries is written to.
	string browseInfoDir()
	{
		string[] jsonPaths = getJSONPaths();
		return jsonPaths.length ? jsonPaths[0] : null;
	}

	/**
	Generate a batch script that writes the browse information of the runtime
	libraries of a compiler to json files named after the compiler version.
	Params:
		compiler = compiler to use
		jsonPath = folder to write the json files to (trailing backslash)
		jsonFiles = out: names of the json files written by the script
	Returns: the script, or null if the compiler or its sources were not found
	*/
	string browseInfoScript(Compiler compiler, string jsonPath, out string[] jsonFiles)
	{
		jsonFiles = null;
		if(compiler == Compiler.GDC)
			return null; // gdc does not write json files of its own
		string tag = getBrowseInfoTag(compiler);
		if(!tag.length)
			return null;

		string exe = compilerDirectories(compiler).getCompilerPath();
		if(compiler == Compiler.LDC)
		{
			string ldmd2 = buildPath(dirName(exe), "ldmd2.exe"); // -d, -c, -o- and -Xf are DMD style switches
			if(std.file.exists(ldmd2))
				exe = ldmd2;
		}
		if(!std.file.exists(exe))
			return null;

		string cmdline = "@echo off\n";

		void emit(string lib, string workdir, string[] options, string[] files)
		{
			if(!files.length)
				return;
			string jsonfile = browseInfoFilename(lib, tag);
			if(canFind(jsonFiles, jsonfile))
				return; // already generated from another import path
			cmdline ~= "cd /d " ~ quoteFilename(workdir) ~ "\n";
			cmdline ~= quoteFilename(exe) ~ " " ~ join(options, " ") ~ " -Xf" ~ quoteFilename(jsonPath ~ jsonfile) ~
				" " ~ join(files, " ") ~ "\n\n";
			jsonFiles ~= jsonfile;
		}

		foreach(s; compiler == Compiler.LDC ? getLDCImportPaths() : getIniImportPaths())
		{
			bool d2 = std.file.exists(s ~ "std\\algorithm.d") || std.file.exists(s ~ "std\\algorithm\\package.d");
			bool d1 = std.file.exists(s ~ "std\\gc.d");
			if(d2)
				emit("phobos", s, [ "-d", "-c", "-o-" ],
					findDRuntimeFiles(s, "std", true) ~ findDRuntimeFiles(s, "etc\\c", true));
			else if(d1)
				emit("phobos1", s, [ "-d", "-c", "-o-" ],
					findDRuntimeFiles(s, "std", false) ~ findDRuntimeFiles(s, "std\\c", false) ~
					findDRuntimeFiles(s, "std\\c\\windows", false) ~ findDRuntimeFiles(s, "std\\windows", false));

			if(std.file.exists(s ~ "object.di") || std.file.exists(s ~ "object.d"))
			{
				string[] options = [ "-d", "-c", "-o-", "-I" ~ buildPath(s, "..\\src") ]; // -I needed since dmd 2.059
				string[] files = [ std.file.exists(s ~ "object.di") ? "object.di" : "object.d" ]; // dmd >=2.068 no longer has object.di
				files ~= findDRuntimeFiles(s, "core", true);
				if(!d2 && !d1)
					files ~= findDRuntimeFiles(s, "std", false); // std of the runtime library, not of phobos
				emit("druntime", s, options, files);
			}
		}
		return jsonFiles.length ? cmdline : null;
	}

	// Remove the version-less browse information files written by earlier versions
	// of Visual D - they are no longer loaded as they do not identify the compiler.
	string[] removeLegacyBrowseInfoFiles()
	{
		string[] removed;
		string jsonPath = browseInfoDir();
		if(!jsonPath.length)
			return removed;
		foreach(lib; browseInfoLibs)
		{
			string file = jsonPath ~ lib ~ ".json";
			if(!std.file.exists(file))
				continue;
			try
				std.file.remove(file);
			catch(Exception)
				continue;
			removed ~= file;
		}
		return removed;
	}

	bool buildPhobosBrowseInfo()
	{
		IVsOutputWindowPane pane = getVisualDOutputPane();
		if(!pane)
			return false;
		scope(exit) release(pane);

		string jsonPath = browseInfoDir();
		if(JSNSearchPath.strip.length == 0) // make the default explicit in the options
		{
			JSNSearchPath ~= "\"$(APPDATA)\\VisualD\\json\\\"";
			saveToRegistry();
			jsonPath = browseInfoDir();
		}
		if(!jsonPath.length)
			return OutputErrorString("cannot determine the folder for the browse information files");

		pane.Clear();
		pane.Activate();
		string msg = "Building JSON browse information files for the D runtime libraries to " ~ jsonPath ~ "\n";
		pane.OutputString(toUTF16z(msg));

		if(!std.file.exists(jsonPath))
		{
			try
			{
				mkdirRecurse(jsonPath[0..$-1]); // normalized dir has trailing slash
			}
			catch(Exception)
			{
				return OutputErrorString(msg = "cannot create directory " ~ jsonPath);
			}
		}

		bool success = false;
		foreach(compiler; Package.GetLibInfos().compilersInUse())
		{
			string[] jsonFiles;
			string cmdline = browseInfoScript(compiler, jsonPath, jsonFiles);
			if(!cmdline.length)
			{
				pane.OutputString(toUTF16z("No runtime library sources found for " ~ compilerId(compiler) ~
					" installed in " ~ compilerDirectories(compiler).InstallDir ~ "\n"));
				continue;
			}

			string names = join(jsonFiles, ", ");
			string cmdfile = jsonPath ~ "buildjson-" ~ getBrowseInfoTag(compiler) ~ ".bat";
			pane.OutputString(toUTF16z("Building " ~ names ~ "\n"));
			if(launchBatchProcess(jsonPath, cmdfile, cmdline, pane))
			{
				pane.OutputString(toUTF16z("Building " ~ names ~ " successful!\n"));
				success = true;
			}
			else
				pane.OutputString(toUTF16z("Building " ~ names ~ " failed!\n"));
		}

		foreach(file; removeLegacyBrowseInfoFiles())
			pane.OutputString(toUTF16z("Removed outdated browse information file " ~ file ~ "\n"));
		return success;
	}

	string findCoverageFile(string srcfile)
	{
		import stdext.path;
		import std.path;
		import std.file;
		import std.string;

		string lstname = std.path.stripExtension(srcfile) ~ ".lst";
		if(std.file.exists(lstname) && std.file.isFile(lstname))
			return lstname;

		string srcpath = stripExtension(toLower(makeFilenameCanonical(srcfile, "")));

		foreach(dir; coverageExecutionDirs)
		{
			if(!isExistingDir(dir))
				continue;

			foreach(string f; dirEntries(dir, SpanMode.shallow))
			{
				char[] fn = baseName(f).dup;
				toLowerInPlace(fn);
				auto ext = extension(fn);
				if(ext != ".lst")
					continue;

				// assume no '-' in file name, cov replaced '\\' with these
				bool isAbs = false;
				if(std.ascii.isAlpha(fn[0]) && fn[1] == '-' && fn[2] == '-')
				{
					// absolute path
					fn[1] = ':';
					isAbs = true;
				}
				for(size_t i = 0; i < fn.length; i++)
					if(fn[i] == '-')
						fn[i] = '\\';

				string fs = to!string(fn);
				if(isAbs)
				{
					fs = removeDotDotPath(fs);
					if(fs[0 .. $-4] == srcpath)
						return std.path.buildPath(dir, f);
				}
				else
				{
					foreach(bdir; coverageBuildDirs)
					{
						string bfile = toLower(makeFilenameCanonical(fs, bdir));
						if(bfile[0 .. $-4] == srcpath)
							return std.path.buildPath(dir, f);
					}
				}
			}
		}
		return null;
	}

	void DeleteCoverageFiles()
	{
		string[] dirs = coverageExecutionDirs;
		Source[] srcs = Package.GetLanguageService().GetSources();
		foreach(src; srcs)
			dirs.addunique(dirName(src.GetFileName()));

		foreach(dir; dirs)
			if(isExistingDir(dir))
			{
				string[] lstfiles;
				foreach(f; std.file.dirEntries(dir, SpanMode.shallow))
					if(icmp(extension(f.name), ".lst") == 0)
						lstfiles ~= f;
				foreach(lst; lstfiles)
					collectException(std.file.remove(lst));
			}

		coverageExecutionDirs = null;
	}

	void addExecutionPath(string dir, string workdir = null)
	{
		dir = makeDirnameCanonical(dir, workdir);
		adduniqueLRU(coverageExecutionDirs, dir, 4);
	}

	void addBuildPath(string dir, string workdir = null)
	{
		dir = makeDirnameCanonical(dir, workdir);
		adduniqueLRU(coverageBuildDirs, dir, 4);
	}

	//////////////////////////////////////////////////////////////////////////////
	void updateDefaultColors()
	{
		scope RegKey keyUserOpts = new RegKey(hUserKey, regConfigRoot ~ regPathToolsOptions, false);
		bool wasDark = keyUserOpts.GetDWORD("lastThemeWasDark") != 0;
		bool isDark = isDarkTheme();
		if (wasDark != isDark)
		{
			scope RegKey keyUserOptsWr = new RegKey(hUserKey, regConfigRoot ~ regPathToolsOptions, true);
			removeColorCache();
			keyUserOptsWr.Set("lastThemeWasDark", isDark);
		}
		LanguageService.updateThemeColors();
		applyToolWindowTheme();
	}

	// The tool windows are Win32 dialogs that would stay light gray in a dark
	// IDE, so hand them the colors of the current color scheme and the service
	// that themes their common controls.
	void applyToolWindowTheme()
	{
		COLORREF windowColor = 0, fieldColor = 0, textColor = 0, frameColor = 0;
		if(IVsUIShell2 shell2 = queryService!(IVsUIShell, IVsUIShell2))
		{
			scope(exit) release(shell2);
			windowColor = shellColor(shell2, VSCOLOR_TOOLWINDOW_BACKGROUND);
			textColor   = shellColor(shell2, VSCOLOR_TOOLWINDOW_TEXT);

			// The text fields should look like the line edits of the IDE, and those
			// use the combo box colors rather than the plain editor window color.
			fieldColor = shellColor(shell2, VSCOLOR_COMBOBOX_BACKGROUND);
			if(!fieldColor)
				fieldColor = shellColor(shell2, VSCOLOR_WINDOW);
			frameColor = shellColor(shell2, VSCOLOR_COMBOBOX_BORDER);
			if(!frameColor)
				frameColor = shellColor(shell2, VSCOLOR_CONTROL_OUTLINE);
		}
		IVsUIShell5 shell5 = queryService!(IVsUIShell, IVsUIShell5);
		scope(exit) release(shell5);
		Widget.setThemeColors(windowColor, fieldColor, textColor, frameColor, shell5);
	}

	// A color of the current color scheme, or 0 if the shell does not know it.
	// The color ids of the different generations of the shell share one number
	// space, so the newer ids can be passed on as plain numbers.
	static COLORREF shellColor(IVsUIShell2 shell, int colorId)
	{
		uint color;
		return SUCCEEDED(shell.GetVSSysColorEx(colorId, &color)) ? cast(COLORREF) color : 0;
	}

	bool isDarkTheme()
	{
		// The registry keys that held the current theme are gone in the newer
		// versions of the IDE, so ask the shell for the color it uses for tool
		// windows and judge by its brightness.
		if(IVsUIShell2 shell2 = queryService!(IVsUIShell, IVsUIShell2))
		{
			scope(exit) release(shell2);
			DWORD col;
			if(SUCCEEDED(shell2.GetVSSysColorEx(VSCOLOR_TOOLWINDOW_BACKGROUND, &col)))
				return isDarkColor(cast(COLORREF)col);
		}

		scope RegKey keyUserOpts = new RegKey(hUserKey, regUserRoot ~ r"\General", false);
		string theme = toUTF8(keyUserOpts.GetString("CurrentTheme")).toLower;
		if (theme == "1ded0138-47ce-435e-84ef-9ec1f439b749" || theme == "{1ded0138-47ce-435e-84ef-9ec1f439b749}")
			return true;

		// VS2015
		scope RegKey keyUserOpts15 = new RegKey(hUserKey, regUserRoot ~ r"\ApplicationPrivateSettings\Microsoft\VisualStudio", false);
		string theme15 = toUTF8(keyUserOpts15.GetString("ColorTheme")).toLower;
		return theme15.endsWith("1ded0138-47ce-435e-84ef-9ec1f439b749");
	}

	bool removeColorCache()
	{
		auto hr = RegDeleteRecursive(hUserKey, regUserRoot ~ r"\FontAndColors\Cache\{E0187991-B458-4F7E-8CA9-42C9A573B56C}");
		return SUCCEEDED(hr);
	}
}

///////////////////////////////////////////////////////////////////////
class WizardFactory : DComObject, IClassFactory
{
	override HRESULT QueryInterface(const IID* riid, void** pvObject)
	{
		if(queryInterface2!(IClassFactory) (this, IID_IClassFactory, riid, pvObject))
			return S_OK;
		return super.QueryInterface(riid, pvObject);
	}

	override HRESULT CreateInstance(IUnknown UnkOuter, const IID* riid, void** pvObject)
	{
		logCall("%s.CreateInstance(riid=%s)", this, _toLog(riid));

		assert(!UnkOuter);
		auto wiz = newCom!ItemWizard;
		return wiz.QueryInterface(riid, pvObject);
	}

	override HRESULT LockServer(const BOOL fLock)
	{
		if(fLock)
			InterlockedIncrement(&g_dllRefCount);
		else
			InterlockedDecrement(&g_dllRefCount);
		return S_OK;
	}

	int lockCount;
}

class ItemWizard : DisposingDispatchObject, dte.IDTWizard
{
	override HRESULT QueryInterface(const IID* riid, void** pvObject)
	{
		if(queryInterface!(dte.IDTWizard) (this, riid, pvObject))
			return S_OK;
		return super.QueryInterface(riid, pvObject);
	}
	override void Dispose()
	{
	}
	override ComTypeInfoHolder getTypeHolder ()
	{
		mixin(LogCallMix);
		return null;
	}

	override HRESULT Execute(/+[in]+/ IDispatch Application,
							 const int hwndOwner,
							 const SAFEARRAY* ContextParams,
							 const SAFEARRAY* CustomParams,
							 /+[in, out]+/ dte.wizardResult* retval)
	{
		mixin(LogCallMix);

		SAFEARRAY* sa = *cast(SAFEARRAY**)ContextParams;
		assert(SafeArrayGetDim(sa) == 1);
		LONG lbound, ubound;
		SafeArrayGetLBound(sa, 1, &lbound);
		SafeArrayGetUBound(sa, 1, &ubound);
		size_t cnt = (ubound - lbound + 1);

		string WizardType, ProjectName, /*ProjectItems,*/ LocalDirectory, ItemName, InstallationDirectory;
		bool silent;

		VARTYPE vt;
		SafeArrayGetVartype(sa, &vt);
		if(vt == VT_VARIANT)
		{
			VARIANT var;
			LONG idx = lbound;
			if(SafeArrayGetElement(sa, &idx, &var) == S_OK && var.vt == VT_BSTR)
				WizardType = to_string(var.bstrVal);
			if(SafeArrayGetElement(sa, &++idx, &var) == S_OK && var.vt == VT_BSTR)
				ProjectName = to_string(var.bstrVal);
			++idx;
			if(SafeArrayGetElement(sa, &++idx, &var) == S_OK && var.vt == VT_BSTR)
				LocalDirectory = to_string(var.bstrVal);
			if(SafeArrayGetElement(sa, &++idx, &var) == S_OK && var.vt == VT_BSTR)
				ItemName = to_string(var.bstrVal);
			if(SafeArrayGetElement(sa, &++idx, &var) == S_OK && var.vt == VT_BSTR)
				InstallationDirectory = to_string(var.bstrVal);
			if(SafeArrayGetElement(sa, &++idx, &var) == S_OK && var.vt == VT_BOOL)
				silent = var.boolVal != 0;
		}

		UtilMessageBox("Sorry, it does not make sense to add a package without specifying a folder.\n" ~
					   "Please use the \"Add new item\" command from the project context menu.",
					   MB_OK, "Visual D - Add package");
		if(retval)
			*retval = dte.wizardResultCancel;
		return S_OK;
	}
}
