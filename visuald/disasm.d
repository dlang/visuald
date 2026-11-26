module visuald.disasm;

import visuald.comutil;
import visuald.dpackage;
import visuald.hierutil;
import visuald.logutil;
import visuald.winctrl;

import sdk.port.base;
import sdk.win32.windef;
import sdk.win32.winuser;
import sdk.win32.ocidl;
import sdk.win32.basetsd;

import sdk.vsi.vsshell;
import sdk.vsi.textmgr;
import sdk.vsi.stdidcmd;
import sdk.vsi.vsshlids;

import std.file : exists, read;
import std.string : lineSplitter;
import std.utf : toUTF16;
import stdext.string : toUTF8Safe;

// Just a hop into the command chain of the text view, to be able to run editor
// commands on it.
class DisasmCommandFilter : DisposingComObject, IOleCommandTarget
{
	IOleCommandTarget mNext;

	override HRESULT QueryInterface(const IID* riid, void** pvObject)
	{
		if(queryInterface!(IOleCommandTarget)(this, riid, pvObject))
			return S_OK;
		return super.QueryInterface(riid, pvObject);
	}

	override void Dispose()
	{
		if(mNext)
			mNext = release(mNext);
	}

	override HRESULT QueryStatus(const GUID* pguidCmdGroup, const uint cCmds, OLECMD* prgCmds, OLECMDTEXT* pCmdText)
	{
		return mNext ? mNext.QueryStatus(pguidCmdGroup, cCmds, prgCmds, pCmdText) : OLECMDERR_E_UNKNOWNGROUP;
	}

	override HRESULT Exec(const GUID* pguidCmdGroup, const uint nCmdID, const uint nCmdexecopt, const VARIANT* pvaIn, VARIANT* pvaOut)
	{
		return mNext ? mNext.Exec(pguidCmdGroup, nCmdID, nCmdexecopt, pvaIn, pvaOut) : OLECMDERR_E_UNKNOWNGROUP;
	}
}

class DisasmPane : DisposingComObject, IVsWindowPane
{
	IServiceProvider mSite;

	Window mParentWindow;   // the window the shell gives to the pane
	Window mPaneWindow;     // our child window that the editor is parented to

	IVsTextLines mBuffer;
	IVsTextView mView;
	bool mBufferRegistered;
	HWND mViewHwnd;        // the window the text manager created for the view

	// The text shown in the editor, until the caller passes the disassembly
	wstring mText;

	int mCurrentLine = -1;   // line to select, 0-based in mText

	// Show text in the window.  Can be called before the shell has created the pane
	// window, the text is then used when the editor gets created.
	void setText(wstring text, int line = -1)
	{
		mText = text;
		mCurrentLine = line;
		if(mBuffer)
		{
			replaceText();
			showLine(line);
		}
	}

	// Scroll to and select the current disassembly line (0-based in the buffer).
	void showLine(int line)
	{
		mCurrentLine = line;
		if(mView is null || line < 0)
			return;
		int count = 0;
		if(FAILED(mBuffer.GetLineCount(&count)) || line >= count)
			return;
		int len = 0;
		if(FAILED(mBuffer.GetLengthOfLine(line, &len)))
			return;
		if(FAILED(mView.SetSelection(line, 0, line, len)))
			return;
		TextSpan span = { iStartLine: line, iStartIndex: 0, iEndLine: line, iEndIndex: len };
		mView.EnsureSpanVisible(span);
	}

	// Create the editor buffer and view, both parented to the pane window.
	HRESULT createEditor(const HWND parent)
	{
		if(mView)
			return S_OK;

		// create the Visual Studio text buffer.
		GUID clsid = CLSID_VsTextBuffer;
		mBuffer = VsLocalCreateInstance!IVsTextLines(&clsid, CLSCTX_INPROC_SERVER);
		if(!mBuffer)
		{
			logCall("disasm: no text buffer");
			return E_FAIL;
		}
		siteObject(mBuffer);

		// The text manager only wires up the full editing behavior of a view for a buffer
		// it knows about, so register this one - it has no document to be registered through.
		if(auto textmgr = queryService!(VsTextManager, IVsTextManager))
		{
			scope(exit) release(textmgr);
			mBufferRegistered = SUCCEEDED(textmgr.RegisterBuffer(mBuffer));
		}

		enum wstring sEmpty = ""w;
		const(WCHAR)* text = mText.length ? mText.ptr : sEmpty.ptr;
		HRESULT hr = mBuffer.InitializeContent(text, cast(int)mText.length);
		if(FAILED(hr))
		{
			logCall("disasm: InitializeContent %08x", hr);
			releaseEditor();
			return hr;
		}

		// The disassembly is generated text, so the user should not edit it.
		// A buffer that refuses the flag is not worth failing the window for.
		mBuffer.SetStateFlags(BSF_USER_READONLY);

		// create the Visual Studio text view.
		clsid = CLSID_VsTextView;
		mView = VsLocalCreateInstance!IVsTextView(&clsid, CLSCTX_INPROC_SERVER);
		if(!mView)
		{
			logCall("disasm: no text view");
			releaseEditor();
			return E_FAIL;
		}
		siteObject(mView);

		INITVIEW initView = INITVIEW.init;
		// The default view has no scrollbars of its own, and the window has no frame
		// scrollbars to borrow, so ask for them.
		hr = mView.Initialize(mBuffer, parent, VIF_HSCROLL | VIF_VSCROLL, &initView);
		if(FAILED(hr))
		{
			logCall("disasm: IVsTextView.Initialize %08x", hr);
			releaseEditor();
			return hr;
		}

		// Get at the command chain of the view, to be able to run editor commands.
		mCmdFilter = new DisasmCommandFilter;
		if(auto hrFilter = mView.AddCommandFilter(mCmdFilter, &mCmdFilter.mNext))
			logCall("disasm: AddCommandFilter %08x", hrFilter);
		else
			mCmdTarget = addref(mCmdFilter.mNext);

		mViewHwnd = GetWindow(cast(HWND)parent, GW_CHILD); // the window the text manager created for the view
		if(!mViewHwnd)
			logCall("disasm: no view window");

		showLine(mCurrentLine);
		focusView();
		return S_OK;
	}

	// Give the editor the keyboard focus, so that it gets the key messages.
	void focusView()
	{
		if(!mView)
			return;
		mView.SendExplicitFocus();
		if(mViewHwnd && GetFocus() != mViewHwnd)
			SetFocus(mViewHwnd);
	}

	// The shell sites the components it creates, and the editor objects build their text
	// model from the services of their site, so do the same for the ones we create.
	void siteObject(IUnknown obj)
	{
		IObjectWithSite site;
		if(FAILED(obj.QueryInterface(&IObjectWithSite.iid, cast(void**)&site)) || !site)
		{
			logCall("disasm: no IObjectWithSite");
			return;
		}
		scope(exit) release(site);
		HRESULT hr = site.SetSite(mSite);
		if(FAILED(hr))
			logCall("disasm: SetSite %08x", hr);
	}

	// The WPF window of the hosted text view does not turn key messages into editor
	// commands, so map the keys relevant for a read only listing to the standard editor
	// command set and run them on the command chain of the view.  The shell offers the
	// key messages of the tool window to the pane in TranslateAccelerator.
	DisasmCommandFilter mCmdFilter;
	IOleCommandTarget mCmdTarget;

	HRESULT execCommand(uint cmd)
	{
		return mCmdTarget ? mCmdTarget.Exec(&CMDSETID_StandardCommandSet2K, cmd, 0, null, null) : E_FAIL;
	}

	// The key bindings the text editor uses are defined in SharedCmdPlace.vsct, use the
	// same mapping here.
	static uint keyCommand(uint vk, uint mods)
	{
		bool shift = (mods & 1) != 0;
		bool ctrl = (mods & 2) != 0;

		switch(vk)
		{
		case VK_LEFT: return ctrl ? (shift ? ECMD_WORDPREV_EXT : ECMD_WORDPREV) : (shift ? ECMD_LEFT_EXT : ECMD_LEFT);
		case VK_RIGHT: return ctrl ? (shift ? ECMD_WORDNEXT_EXT : ECMD_WORDNEXT) : (shift ? ECMD_RIGHT_EXT : ECMD_RIGHT);
		case VK_UP: return ctrl ? ECMD_SCROLLUP : (shift ? ECMD_UP_EXT : ECMD_UP);
		case VK_DOWN: return ctrl ? ECMD_SCROLLDN : (shift ? ECMD_DOWN_EXT : ECMD_DOWN);
		case VK_HOME: return ctrl ? (shift ? ECMD_HOME_EXT : ECMD_HOME) : (shift ? ECMD_BOL_EXT : ECMD_BOL);
		case VK_END: return ctrl ? (shift ? ECMD_END_EXT : ECMD_END) : (shift ? ECMD_EOL_EXT : ECMD_EOL);
		case VK_PRIOR: return ctrl ? (shift ? ECMD_TOPLINE_EXT : ECMD_TOPLINE) : (shift ? ECMD_PAGEUP_EXT : ECMD_PAGEUP);
		case VK_NEXT: return ctrl ? (shift ? ECMD_BOTTOMLINE_EXT : ECMD_BOTTOMLINE) : (shift ? ECMD_PAGEDN_EXT : ECMD_PAGEDN);
		case VK_F3: return shift ? ECMD_FINDPREV : ECMD_FINDNEXT;
		default: break;
		}

		if(!ctrl)
			return 0;

		switch(vk)
		{
		case 'A': return ECMD_SELECTALL;
		case 'C': return ECMD_COPY;
		case 'F': return ECMD_FIND;
		case 'H': return ECMD_REPLACE;
		case 'G': return ECMD_GOTOLINE;
		default: return 0;
		}
	}

	// InitializeContent only works on a brand new buffer, so text that arrives later
	// has to go through the line editing interface of the existing buffer.
	void replaceText()
	{
		int lastLine = 0, lastCol = 0;
		if(FAILED(mBuffer.GetLastLineIndex(&lastLine, &lastCol)))
			return;

		// A read only buffer refuses every edit, not only the ones of the user, so the
		// flag has to be lifted for the replacement and restored afterwards.
		DWORD flags = 0;
		bool restoreReadOnly = S_OK == mBuffer.GetStateFlags(&flags) && (flags & BSF_USER_READONLY) != 0;
		if(restoreReadOnly)
			mBuffer.SetStateFlags(flags & ~BSF_USER_READONLY);

		// The buffer takes the text as a character pointer, so pass it null terminated
		auto wztext = mText ~ '\0';
		const(WCHAR)* text = mText.length ? wztext.ptr : null;
		int len = cast(int)mText.length;
		HRESULT hr = mBuffer.ReplaceLines(0, 0, lastLine, lastCol, text, len, null);

		if(restoreReadOnly)
			mBuffer.SetStateFlags(flags);

		if(FAILED(hr))
			logCall("disasm: ReplaceLines %08x to %d,%d len %d", hr, lastLine, lastCol, len);
	}

	// Unregister the view with the text manager and let go of both objects, so that a
	// later pane window gets a fresh buffer and view instead of one whose window the
	// shell has destroyed already.
	void releaseEditor()
	{
		if(mView)
		{
			if(mCmdFilter)
				mView.RemoveCommandFilter(mCmdFilter);
			if(auto textmgr = queryService!(VsTextManager, IVsTextManager))
			{
				scope(exit) release(textmgr);
				textmgr.UnregisterView(mView);
			}
			mView.CloseView();
			mView = release(mView);
		}
		mCmdTarget = release(mCmdTarget);
		mCmdFilter = release(mCmdFilter);
		if(mBuffer && mBufferRegistered)
		{
			mBufferRegistered = false;
			if(auto textmgr = queryService!(VsTextManager, IVsTextManager))
			{
				scope(exit) release(textmgr);
				textmgr.UnregisterBuffer(mBuffer);
			}
		}
		mBuffer = release(mBuffer);
		mViewHwnd = null;
	}

	override HRESULT QueryInterface(const IID* riid, void** pvObject)
	{
		if(queryInterface!(IVsWindowPane) (this, riid, pvObject))
			return S_OK;

		// avoid debug output
		if(*riid == IVsCodeWindow.iid || *riid == IServiceProvider.iid || *riid == IVsTextView.iid)
			return E_NOINTERFACE;

		return super.QueryInterface(riid, pvObject);
	}

	override void Dispose()
	{
		if(sDisasmPane is this)
			sDisasmPane = null;
		releaseEditor();
		disposeWindows();
		mSite = release(mSite);
	}

	HRESULT SetSite(/+[in]+/ IServiceProvider psp)
	{
		mixin(LogCallMix2);
		if(psp is null)
		{
			if(sDisasmPane is this)
				sDisasmPane = null;
		}
		else if(sDisasmPane is null)
			sDisasmPane = this; // the shell may recreate the pane of an already existing window
		mSite = release(mSite);
		mSite = addref(psp);
		return S_OK;
	}

	HRESULT LoadViewState(/+[in]+/ IStream pstream)
	{
		mixin(LogCallMix2);
		return returnError(E_NOTIMPL);
	}
	HRESULT SaveViewState(/+[in]+/ IStream pstream)
	{
		mixin(LogCallMix2);
		return returnError(E_NOTIMPL);
	}
	HRESULT TranslateAccelerator(MSG* msg)
	{
		if(msg.message == WM_KEYDOWN || msg.message == WM_SYSKEYDOWN)
		{
			uint mods = ((GetKeyState(VK_SHIFT) & 0x8000) ? 1 : 0) | ((GetKeyState(VK_CONTROL) & 0x8000) ? 2 : 0);
			if(uint cmd = keyCommand(cast(uint)msg.wParam, mods))
				if(SUCCEEDED(execCommand(cmd)))
					return S_OK;
		}
		return E_NOTIMPL;
	}

	HRESULT CreatePaneWindow(const HWND hwndParent, const int x, const int y, const int cx, const int cy,
							 /+[out]+/ HWND *hwnd)
	{
		mixin(LogCallMix2);

		// The shell sizes the window it gives to the pane, but it does not report later
		// size changes to the pane, and the editor view does not follow the size of its
		// parent window, so own a child window that both of them can be tracked in.
		mParentWindow = new Window(hwndParent);
		mParentWindow.watchSize(&DisasmPane._OnParentResize);

		mPaneWindow = new Window(mParentWindow);
		mPaneWindow.setRect(x, y, cx, cy);

		// The shell recreates the pane window each time the tool window is shown again,
		// and the editor of the previous one is gone with it.
		releaseEditor();

		// A pane window that reports failure leaves the tool window unusable for the
		// rest of the session, so never fail here, and let the shell finish the window.
		createEditor(mPaneWindow.hwnd);

		// The shell focuses the window reported here when the tool window is activated,
		// so report the editor itself rather than the window holding it.
		*hwnd = mViewHwnd ? mViewHwnd : mPaneWindow.hwnd;

		_CheckSize();
		return S_OK;
	}
	HRESULT GetDefaultSize(/+[out]+/ SIZE *psize)
	{
		mixin(LogCallMix2);
		psize.cx = scaleSystemPixels(310);
		psize.cy = scaleSystemPixels(210);
		return S_OK;
	}
	HRESULT ClosePane()
	{
		mixin(LogCallMix2);
		releaseEditor();
		disposeWindows();
		return S_OK;
	}

	void disposeWindows()
	{
		if(mPaneWindow)
		{
			mPaneWindow.Dispose();
			mPaneWindow = null;
		}
		if(mParentWindow)
		{
			mParentWindow.Dispose();
			mParentWindow = null;
		}
	}

	// Keep the pane window and the editor the size of the window the shell gave us.
	void _CheckSize()
	{
		if(!mParentWindow || !mPaneWindow)
			return;

		RECT r;
		if(!mParentWindow.GetClientRect(&r))
			return;
		int cw = r.right - r.left;
		int ch = r.bottom - r.top;
		mPaneWindow.setRect(0, 0, cw, ch);

		// The text manager creates the windows of the view below the parent it is given,
		// but does not resize them when that window changes.
		for(HWND child = GetWindow(mPaneWindow.hwnd, GW_CHILD); child; child = GetWindow(child, GW_HWNDNEXT))
		{
			ShowWindow(child, SW_SHOW);
			MoveWindow(child, 0, 0, cw, ch, true);
		}
	}

	// Called for each size change of the window the shell gave the pane, through a
	// subclass procedure, so that the editor is resized while the tool window is
	// dragged rather than only when the shell gets round to polling the pane.
	extern(D) void _OnParentResize()
	{
		_CheckSize();
	}
}

private __gshared IVsWindowFrame sWindowFrame;
private	__gshared DisasmPane sDisasmPane;

// The text last shown in the window, so that showing it again does not lose the listing
private __gshared wstring sDisasmText;

bool createDisasmWindow()
{
	if(sWindowFrame)
		return true;

	auto pIVsUIShell = ComPtr!(IVsUIShell)(queryService!(IVsUIShell), false);
	if(!pIVsUIShell)
		return false;

	sDisasmPane = newCom!DisasmPane();
	const(wchar)* caption = "Compile and Disassemble"w.ptr;
	HRESULT hr = pIVsUIShell.CreateToolWindow(CTW_fInitNew, 0, sDisasmPane,
											  &GUID_NULL, &g_DisasmWinCLSID, &GUID_NULL,
											  null, caption, null, &sWindowFrame);
	if(FAILED(hr))
	{
		// The shell may still hold the tool window registered from an attempt that
		// failed while its pane window was created, and then refuses a new one.
		sWindowFrame = null;
		hr = pIVsUIShell.FindToolWindow(FTW_fForceCreate, &g_DisasmWinCLSID, &sWindowFrame);
		if(FAILED(hr) || !sWindowFrame)
		{
			returnError(hr);
			sDisasmPane = null;
			return false;
		}
		// The window belongs to the pane created by the earlier attempt, and that pane
		// registers itself as the one to receive the text.
	}
	return true;
}

bool showDisasmWindow(wstring text = sDisasmText, int line = -1)
{
	if(!createDisasmWindow())
		return false;

	sDisasmText = text;
	if(sDisasmPane)
		sDisasmPane.setText(text, line);

	if(FAILED(sWindowFrame.Show()))
		return false;
	return true;
}

bool closeDisasmWindow()
{
	if(sWindowFrame)
	{
		sWindowFrame.Hide();
		sWindowFrame = release(sWindowFrame);
	}
	return true;
}

// Show the disassembly in "filename" in the window, and select "line" (1-based, -1 for none)
bool showDisasmFile(string filename, int line = -1)
{
	if(filename.length == 0 || !exists(filename))
		return false;
	auto text = readDisasmText(filename);
	if(text.length == 0)
		return false;
	return showDisasmWindow(text, line - 1);
}

// Move the selection in an already open window to "line" (1-based), without showing the window
bool updateDisasmLine(int line)
{
	if(sDisasmPane is null)
		return false;
	sDisasmPane.showLine(line - 1);
	return true;
}

// Read a disassembly dump as the text of the editor, with the line endings the buffer expects
wstring readDisasmText(string filename)
{
	string text = cast(string) read(filename);
	if(text.length >= 3 && text[0] == 0xEF && text[1] == 0xBB && text[2] == 0xBF)
		text = text[3..$]; // skip UTF-8 BOM
	wstring res;
	foreach(line; lineSplitter(text))
	{
		if(res.length)
			res ~= "\r\n"w;
		res ~= toUTF16(toUTF8Safe(line));
	}
	return res;
}
