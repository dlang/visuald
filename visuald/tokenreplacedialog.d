// This file is part of Visual D
//
// Visual D integrates the D programming language into Visual Studio
// Copyright (c) 2010-2011 by Rainer Schuetze, All Rights Reserved
//
// Distributed under the Boost Software License, Version 1.0.
// See accompanying file LICENSE.txt or copy at http://www.boost.org/LICENSE_1_0.txt

module visuald.tokenreplacedialog;

import visuald.windows;
import visuald.winctrl;
import visuald.comutil;
import visuald.logutil;
import visuald.hierutil;
import visuald.stringutil;
import visuald.pkgutil;
import visuald.wmmsg;
import visuald.dpackage;
import visuald.dimagelist;
import visuald.tokenreplace;
import visuald.register;

import sdk.win32.commctrl;
import sdk.vsi.vsshell;
import sdk.vsi.vsshell80;
import dte80a = sdk.vsi.dte80a;
import dte80 = sdk.vsi.dte80;

import std.algorithm;
import std.conv;

import stdext.array;

private IVsWindowFrame sWindowFrame;
private	TokenReplacePane sSearchPane;

// The pane window is kept flush with its parent, because that window belongs to the
// shell and is not painted with the current color scheme: a margin there could show
// through as a light border. All the space around the controls is added by the
// background window, which is ours and is themed.
const int  kPaneMargin = 0;
const int  kBackMargin = 12; // margin around the controls
const int  kRowSpacing = 6;  // vertical gap between control rows
const int  kButtonGap  = 8;  // gap between the fields and the button column
const int  kOptionGap  = 4;  // horizontal gap between the check box options

bool showTokenReplaceWindow(bool replace)
{
	if(!sWindowFrame)
	{
		auto pIVsUIShell = ComPtr!(IVsUIShell)(queryService!(IVsUIShell), false);
		if(!pIVsUIShell)
			return false;

		sSearchPane = newCom!TokenReplacePane();
		const(wchar)* caption = "Visual D Token Search/Replace"w.ptr;
		HRESULT hr;
		hr = pIVsUIShell.CreateToolWindow(CTW_fInitNew, 0, sSearchPane, 
										  &GUID_NULL, &g_tokenReplaceWinCLSID, &GUID_NULL, 
										  null, caption, null, &sWindowFrame);
		if(!SUCCEEDED(hr))
		{
			sSearchPane = null;
			return false;
		}
	}
	if(FAILED(sWindowFrame.Show()))
		return false;
	BOOL fHandled;
	sSearchPane._OnSetFocus(0, 0, 0, fHandled);
	return fHandled != 0;
}

bool findNextTokenReplace(bool up)
{
	if(!sSearchPane)
		return false;
	return sSearchPane._DoFindNext(up) == 0;
}

bool closeTokenReplaceWindow()
{
	sWindowFrame = release(sWindowFrame);
	sSearchPane = null;
	return true;
}

class TokenReplaceWindowBack : Dialog
{
	this(Window parent, TokenReplacePane pane)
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
	
	TokenReplacePane mPane;
}

class TokenReplacePane : DisposingComObject, IVsWindowPane
{
	IServiceProvider mSite;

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
		mSite = release(mSite);
	}
	
	HRESULT SetSite(/+[in]+/ IServiceProvider pSP)
	{
		mixin(LogCallMix2);
		mSite = release(mSite);
		mSite = addref(pSP);
		return S_OK;
	}
	
	HRESULT CreatePaneWindow(const HWND hwndParent, const int x, const int y, const int cx, const int cy,
	                         /+[out]+/ HWND *hwnd)
	{
		mixin(LogCallMix2);

		_wndParent = new Window(hwndParent);
		_wndParent.watchSize(&TokenReplacePane._OnParentResize);
		_wndBack = new TokenReplaceWindowBack(_wndParent, this);

		BOOL fHandled;
		_OnInitDialog(WM_INITDIALOG, 0, 0, fHandled);
		_CheckSize();
		RECT r;
		_wndBack.GetClientRect(&r);
		_layoutViews(r.right - r.left, r.bottom - r.top);

		_wndBack.setVisible(true);
		return S_OK;
	}
	HRESULT GetDefaultSize(/+[out]+/ SIZE *psize)
	{
		mixin(LogCallMix2);
		psize.cx = scaleSystemPixels(560);
		psize.cy = scaleSystemPixels(320);
		return S_OK;
	}
	HRESULT ClosePane()
	{
		mixin(LogCallMix2);
		if(_wndParent)
		{
			_WriteStateToRegistry();

			_wndParent.Dispose();
			_wndParent = null;
			_wndBack = null;
			_wndToolbar = null;
			
			_wndFindLabel = null;
			_wndFindText = null;
			_wndReplaceLabel = null;
			_wndReplaceText = null;
			_wndMatchCase = null;
			_wndMatchBraces = null;
			_wndIncComment = null;
			_wndReplaceCase = null;
			_wndLookInLabel = null;
			_wndLookIn = null;
			_wndNext = null;
			_wndPrev = null;
			_wndReplace = null;
			_wndReplaceAll = null;
			_wndClose = null;
			
			if(_himlToolbar)
				ImageList_Destroy(_himlToolbar);

			mDlgFont = deleteDialogFont(mDlgFont);
		}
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
		if(msg.message == WM_TIMER)
			_CheckSize();
		
		if(msg.message == WM_TIMER || msg.message == WM_SYSTIMER)
			return E_NOTIMPL; // do not flood debug output
		
		logMessage("TranslateAccelerator", msg.hwnd, msg.message, msg.wParam, msg.lParam);
		
		BOOL fHandled;
		LRESULT hrRet = _HandleMessage(msg.hwnd, msg.message, msg.wParam, msg.lParam, fHandled);

		if(fHandled)
			return cast(HRESULT)hrRet;
		return E_NOTIMPL;
	}

	///////////////////////////////////////////////////////////////////

	// the following has been ported from the FlatSolutionExplorer project
private:
	Window _wndParent;
	TokenReplaceWindowBack _wndBack;
	ToolBar _wndToolbar;
	HIMAGELIST _himlToolbar;
	ReplaceOptions _options;
	
	HFONT mDlgFont;
	int mTextHeight;
	int mTextWidth;
	Label         _wndFindLabel;
	MultiLineText _wndFindText;
	Label         _wndReplaceLabel;
	MultiLineText _wndReplaceText;
	CheckBox      _wndMatchCase;
	CheckBox      _wndMatchBraces;
	CheckBox      _wndIncComment;
	CheckBox      _wndReplaceCase;
	Label         _wndLookInLabel;
	ComboBox      _wndLookIn;
	Button        _wndNext;
	Button        _wndPrev;
	Button        _wndReplace;
	Button        _wndReplaceAll;
	Button        _wndClose;
		
	static HINSTANCE getInstance() { return Widget.getInstance(); }

	LRESULT _WindowProc(HWND hWnd, uint uMsg, WPARAM wParam, LPARAM lParam, ref BOOL fHandled) 
	{
		if(uMsg != WM_NOTIFY)
			logMessage("_WindowProc", hWnd, uMsg, wParam, lParam);
		
		return _HandleMessage(hWnd, uMsg, wParam, lParam, fHandled);
	}
	
	LRESULT _HandleMessage(HWND hWnd, uint uMsg, WPARAM wParam, LPARAM lParam, ref BOOL fHandled) 
	{
		switch(uMsg)
		{
		case WM_CREATE:
		case WM_INITDIALOG:
			return _OnInitDialog(uMsg, wParam, lParam, fHandled);
		case WM_DESTROY:
			return _OnDestroy(uMsg, wParam, lParam, fHandled);
		case WM_SIZE:
			if(hWnd == _wndBack.hwnd)
				return _OnSize(uMsg, wParam, lParam, fHandled);
			break;
		case WM_KEYDOWN:
		case WM_SYSKEYDOWN:
			return _OnKeyDown(uMsg, wParam, lParam, fHandled);
		case WM_NCACTIVATE:
		case WM_SETFOCUS:
			return _OnSetFocus(uMsg, wParam, lParam, fHandled);
		case WM_COMMAND:
			ushort id = LOWORD(wParam);
			ushort code = HIWORD(wParam);
			
//			if(id == IDC_FINDTEXT && code == EN_CHANGE)
//				return _OnFileWheelChanged(id, code, hWnd, fHandled);
			
			if(code == BN_CLICKED)
			{
				switch(id)
				{
				case IDC_FINDCLOSE:
					sWindowFrame.Hide();
					return 0;
				case IDC_FINDNEXT:
					return _DoFindNext(false);
				case IDC_FINDPREV:
					return _DoFindNext(true);

				case IDC_REPLACE:
					return _OnReplace();
				case IDC_REPLACEALL:
					return _OnReplaceAll();
				default:
					break;
				}
			}
			break;
/+
		case WM_NCCALCSIZE:
			return _OnCalcSize(uMsg, wParam, lParam, fHandled);
		case WM_CONTEXTMENU:
			return _OnContextMenu(uMsg, wParam, lParam, fHandled);
		case WM_NOTIFY:
			if (nmhdr.idFrom == IDC_TOOLBAR && nmhdr.code == TBN_GETINFOTIP)
				return _OnToolbarGetInfoTip(wParam, nmhdr, fHandled);
			break;
+/
		default:
			break;
		}
		return 0;
	}

	LRESULT _OnInitDialog(UINT uiMsg, WPARAM wParam, LPARAM lParam, ref BOOL fHandled)
	{
		if(_wndFindLabel)
			return S_OK;

		updateEnvironmentFont();
		if(!mDlgFont)
			mDlgFont = newDialogFont();

		int fHeight, fWidth;
		GetFontMetrics(mDlgFont, fWidth, fHeight);
		mTextHeight = fHeight + 4;
		mTextWidth = fWidth;

		_wndFindLabel   = new Label(_wndBack, "Fi&nd what:", -1);
		_wndFindText    = new MultiLineText(_wndBack, "", IDC_FINDTEXT);
		_wndNext        = new Button(_wndBack, "&Find Next", IDC_FINDNEXT);
		_wndPrev        = new Button(_wndBack, "Find &Previous", IDC_FINDPREV);
		_wndReplaceLabel = new Label(_wndBack, "Re&place with:", -1);
		_wndReplaceText = new MultiLineText(_wndBack, "", IDC_REPLACETEXT);
		_wndReplace     = new Button(_wndBack, "&Replace", IDC_REPLACE);
		_wndReplaceAll  = new Button(_wndBack, "Replace &All", IDC_REPLACEALL);
		_wndLookInLabel = new Label(_wndBack, "&Look in:", -1);
		_wndLookIn      = new ComboBox(_wndBack, [ "Current Document", "Current Selection"
			/*, "Current Project", "Current Solution"*/ ], false, IDC_FINDLOOKIN);
		_wndMatchCase   = new CheckBox(_wndBack, "Match &case", IDC_FINDMATCHCASE);
		_wndMatchBraces = new CheckBox(_wndBack, "Match &braces", IDC_FINDMATCHBRACES);
		_wndIncComment  = new CheckBox(_wndBack, "&Include preceding spaces and comments", IDC_FINDINCCOMMENT);
		_wndReplaceCase = new CheckBox(_wndBack, "&Keep Case", IDC_REPLACECASE);
		_wndClose       = new Button(_wndBack, "Close", IDC_FINDCLOSE);

		_wndMatchCase  .AddWindowStyle(WS_TABSTOP);
		_wndMatchBraces.AddWindowStyle(WS_TABSTOP);
		_wndIncComment .AddWindowStyle(WS_TABSTOP);

		_createTips();

		_wndBack.applyTheme();

		_ReadStateFromRegistry();

		RECT r;
		_wndBack.GetClientRect(&r);
		_layoutViews(r.right - r.left, r.bottom - r.top);
		// _InitializeToolbar();
		return S_OK;
	}

	// The hints shown while the mouse rests on one of the controls
	void _createTips()
	{
		_wndFindText.setTip("A sequence of D tokens to search for.\n" ~
			"$NAME captures any sequence of tokens, $_identNAME an identifier, $_exprNAME a brace matched expression.");
		_wndNext.setTip("Selects the next match after the caret, or the first one in the document if there is none.");
		_wndPrev.setTip("Selects the last match before the selection.");
		_wndReplaceText.setTip("The text to put in place of a match.\n" ~
			"Each $ token of the search text is replaced by what it captured, $* by the whole match.");
		_wndReplace.setTip("Replaces the selection if it matches the search text exactly, and selects the next match.");
		_wndReplaceAll.setTip("Replaces every match of the search text, in the whole document or in the selection.");
		_wndLookIn.setTip("The part of the document that Replace All changes.");
		_wndMatchCase.setTip("Distinguish upper and lower case when matching identifiers.");
		_wndMatchBraces.setTip("A captured sequence must have its parentheses and braces balanced, so that it does not " ~
			"run past the end of the construct it belongs to.");
		_wndIncComment.setTip("The whitespace and comments in front of a match are replaced along with it.");
		_wndClose.setTip("Hides the window.");
	}

	LRESULT _OnDestroy(UINT uiMsg, WPARAM wParam, LPARAM lParam, ref BOOL fHandled)
	{
		if (_himlToolbar)
		{
			_wndToolbar.SendMessage(TB_SETIMAGELIST, 0, cast(LPARAM)null);
			ImageList_Destroy(_himlToolbar);
			_himlToolbar = null;
		}

		fHandled = TRUE;
		// return CComCompositeControl<CFlatSolutionExplorer>::OnDestroy(uiMsg, wParam, lParam, fHandled);
		return 0;
	}

	LRESULT _OnKeyDown(UINT uiMsg, WPARAM wParam, LPARAM lParam, ref BOOL fHandled)
	{
		UINT vKey = LOWORD(wParam);
		switch(vKey)
		{
			case VK_ESCAPE:
				sWindowFrame.Hide();
				break;
			default:
				break;
		}
		return 0;
	}
	
	void _CheckSize()
	{
		RECT r, br;
		_wndParent.GetClientRect(&r);
		_wndBack.GetClientRect(&br);
		if(br.right - br.left != r.right - r.left - 2*kPaneMargin || 
		   br.bottom - br.top != r.bottom - r.top - 2*kPaneMargin)
			_wndBack.setRect(kPaneMargin, kPaneMargin, 
							 r.right - r.left - 2*kPaneMargin, r.bottom - r.top - 2*kPaneMargin);
	}

	// Called for each size change of the parent window, through a subclass procedure.
	// Resizing the pane window here lays out the controls while the tool window is
	// dragged, instead of only when the shell gets round to polling the pane.
	extern(D) void _OnParentResize()
	{
		_CheckSize();
	}

	// Adjust child control sizes
	void _layoutViews(int cw, int ch)
	{
		if(!_wndFindText)
			return;

		// The metrics below are written for 96 dpi, while the window is sized in
		// physical pixels and the font is scaled for the display
		HWND hwndBack = _wndBack.hwnd;
		int margin = scalePixels(hwndBack, kBackMargin); // kToolBarAtTop ? kToolBarHeight : 1;
		int lineh = mTextHeight;
		int pad = scalePixels(hwndBack, 4); // extra height of the fields and the buttons
		int combh = mTextHeight + pad;
		int spacing = scalePixels(hwndBack, kRowSpacing);
		int btnGap = scalePixels(hwndBack, kButtonGap);
		int optionGap = scalePixels(hwndBack, kOptionGap);
		int btnh = mTextHeight + pad;
		if(cw < mTextWidth * 30 || ch < 3 * lineh + combh)
			return;  // window not sized yet

		// Wide enough for the widest button caption, such as "Find Previous"
		int btnw = max(mTextWidth * 14, scalePixels(hwndBack, 75));
		foreach(btn; [ _wndNext, _wndPrev, _wndReplace, _wndReplaceAll, _wndClose ])
			btnw = max(btnw, cast(int)btn.getTextWidth(btn.GetWindowText()) + 2 * mTextWidth);

		int x = margin;
		int btnx = max(cw - margin - btnw, x + mTextWidth * 10);
		int w = btnx - btnGap - x;

		// options laid out left to right, like the Find/Replace dialog
		int checkboxWidth(Widget wdg)
		{
			return cast(int)wdg.getTextWidth(wdg.GetWindowText()) + mTextWidth * 3;
		}
		Widget[] boxes = [ _wndMatchCase, _wndMatchBraces, _wndIncComment ];
		int[] boxX, boxY, boxW;
		int bx = 0, by = 0, nrows = 1;
		foreach(cb; boxes)
		{
			int cbw = checkboxWidth(cb);
			if(cbw > w)
				cbw = w;  // a long option must not reach into the button column
			if(bx > 0 && bx + cbw > w)
			{
				bx = 0;
				by += lineh;
				nrows++;
			}
			boxX ~= bx; boxY ~= by; boxW ~= cbw;
			bx += cbw + optionGap + mTextWidth;
		}

		// the two multi line fields share the space left by the fixed rows
		int fields = ch - 2 * margin - (2 * lineh + combh + nrows * lineh) - (4 + nrows) * spacing;
		int minh = 2 * btnh + (btnh - lineh)/2 - lineh; // space for the two buttons of a group
		if(fields < 2 * minh)
			return; // Not enough room for both fields: keep the last usable layout
		int h1 = max(minh, fields / 2);
		int h2 = max(minh, fields - h1);

		int top = margin;
		int btny = top - (btnh - lineh)/2;
		_wndFindLabel.setRect(x, top, w, lineh);
		_wndNext.setRect(btnx, btny, btnw, btnh);
		top += lineh + spacing;

		_wndFindText.setRect(x, top, w, h1);
		_wndPrev.setRect(btnx, btny + btnh + spacing, btnw, btnh);
		top += h1 + spacing;

		btny = top - (btnh - lineh)/2;
		_wndReplaceLabel.setRect(x, top, w, lineh);
		_wndReplace.setRect(btnx, btny, btnw, btnh);
		top += lineh + spacing;

		_wndReplaceText.setRect(x, top, w, h2);
		_wndReplaceAll.setRect(btnx, btny + btnh + spacing, btnw, btnh);
		top += h2 + spacing;

		int lblw = mTextWidth * 10;
		_wndLookInLabel.setRect(x, top + (combh - lineh)/2, lblw, lineh);
		_wndLookIn.setRect(x + lblw, top, w - lblw, combh);
		top += combh + spacing;

		foreach(i, cb; boxes)
			cb.setRect(x + boxX[i], top + boxY[i], boxW[i], lineh);
		_wndClose.setRect(btnx, top + by + (lineh - btnh)/2, btnw, btnh);
version(none)
{
		_wndReplaceCase .setRect(x, top + nrows * lineh, w, lineh);
}
else
{
		_wndReplaceCase.setVisible(false);
	}
	}
	
	LRESULT _OnSize(UINT uiMsg, WPARAM wParam, LPARAM lParam, ref BOOL fHandled)
	{
		int cx = LOWORD(lParam);
		int cy = HIWORD(lParam);

		_layoutViews(cx, cy);
		return 0;
	}

	LRESULT _OnSetFocus(UINT uiMsg, WPARAM wParam, LPARAM lParam, ref BOOL fHandled)
	{
		// Skip the CComCompositeControl handling
		// CComControl<CFlatSolutionExplorer, CAxDialogImpl<CFlatSolutionExplorer>>::OnSetFocus(uiMsg, wParam, lParam, fHandled);

		// The IDE does not announce a change of the color scheme, so pick up the
		// current colors when the window becomes active
		Package.GetGlobalOptions().applyToolWindowTheme();

		if(_wndFindText)
		{
			_wndFindText.SetFocus();
			_wndFindText.SendMessage(EM_SETSEL, 0, cast(LPARAM)-1);
			fHandled = TRUE;
		}
		return 0;
	}

	void _OptionsToDialog()
	{
		_wndReplaceCase .setChecked(_options.keepCase);
		_wndIncComment  .setChecked(_options.includePretext);
		_wndMatchBraces .setChecked(_options.matchBrackets);
		_wndMatchCase   .setChecked(_options.matchCase);
	}
	
	void _DialogToOptions()
	{
		_options.keepCase       = _wndReplaceCase .isChecked();
		_options.includePretext = _wndIncComment  .isChecked();
		_options.matchBrackets  = _wndMatchBraces .isChecked();
		_options.matchCase      = _wndMatchCase   .isChecked();
	}
	
	RegKey _GetCurrentRegKey(bool write)
	{
		GlobalOptions opt = Package.GetGlobalOptions();
		opt.getRegistryRoot();
		wstring regPath = opt.regUserRoot ~ regPathToolsOptions;
		regPath ~= "\\TokenReplaceWindow"w;
		return new RegKey(opt.hUserKey, regPath, write);
	}
	
	bool _WriteStateToRegistry()
	{
		try
		{
			_DialogToOptions();
			scope RegKey keyWinOpts = _GetCurrentRegKey(true);
			keyWinOpts.Set("keepCase"w, _options.keepCase);
			keyWinOpts.Set("matchCase"w, _options.matchCase);
			keyWinOpts.Set("includePretext"w, _options.includePretext);
			keyWinOpts.Set("matchBrackets"w, _options.matchBrackets);
			
			keyWinOpts.Set("findText"w, _wndFindText.getWText());
			keyWinOpts.Set("replaceText"w, _wndReplaceText.getWText());
			keyWinOpts.Set("lookIn"w, _wndLookIn.getSelection());
		}
		catch(Exception e)
		{
			return false;
		}
		return true;
	}
	
	bool _ReadStateFromRegistry()
	{
		try
		{
			scope RegKey keyWinOpts = _GetCurrentRegKey(false);
			_options.keepCase       = keyWinOpts.GetDWORD("keepCase"w, _options.keepCase) != 0;
			_options.matchCase      = keyWinOpts.GetDWORD("matchCase"w, _options.matchCase) != 0;
			_options.includePretext = keyWinOpts.GetDWORD("includePretext"w, _options.includePretext) != 0;
			_options.matchBrackets  = keyWinOpts.GetDWORD("matchBrackets"w, _options.matchBrackets) != 0;
			
			_wndFindText.setText(keyWinOpts.GetString("findText"w, _wndFindText.getWText()));
			_wndReplaceText.setText(keyWinOpts.GetString("replaceText"w, _wndReplaceText.getWText()));
			_wndLookIn.setSelection(keyWinOpts.GetDWORD("lookIn"w, _wndLookIn.getSelection()));
			_OptionsToDialog();
		}
		catch(Exception e)
		{
			return false;
		}
		return true;
	}
	
	// replaceMode -1: find last, 0: find first, 1:replace once if full match, 2+: replace all
	int _ReplaceNextInSpan(IVsTextLines buffer, IVsTextView view, int replaceMode,
						   int startLine, int startCol, int endLine, int endCol)
	{
		BSTR text;
		if(buffer.GetLineText(startLine, startCol, endLine, endCol, &text) != S_OK)
			return 0;
		wstring wtxt = wdetachBSTR(text);

		_options.findOnly = (replaceMode <= 0);
		_options.findMultiple = (replaceMode < 0);
		
		wstring search = _wndFindText.getWText();
		wstring replace = _wndReplaceText.getWText();
		ReplaceRange[] ranges;
		wstring ntxt = replaceTokenSequence(wtxt, startLine, startCol, search, replace, _options, &ranges);
		if(ranges.length == 0)
			return 0;
		
		if(replaceMode <= 0)
		{
			size_t idx = replaceMode < 0 ? ranges.length - 1 : 0;
			if(view)
				view.SetSelection(ranges[idx].startlineno, ranges[idx].startcolumn,
								  ranges[idx].endlineno,   ranges[idx].endcolumn);
			else
				NavigateTo(buffer, ranges[idx].startlineno, ranges[idx].startcolumn,
				                   ranges[idx].endlineno,   ranges[idx].endcolumn);
		}
		else
		{
			if(replaceMode == 1)
			{
				if(ranges.length > 1)
					return 0;
				if(ranges[0].startlineno != startLine || ranges[0].startcolumn != startCol ||
				   ranges[0].endlineno != endLine || ranges[0].endcolumn != endCol)
					return 0;
			}
			IVsCompoundAction compAct = qi_cast!IVsCompoundAction(view);
			if(compAct)
				compAct.OpenCompoundAction("Replace tokens"w.ptr);
			scope(exit) if(compAct)
			{
				compAct.CloseCompoundAction();
				compAct.Release();
			}
			
			int lastReplaceLine, lastReplaceColumn;
			int diffLines, diffColumns;
			for(int i = 0; i < ranges.length; i++)
			{
				int startlineno = ranges[i].startlineno + diffLines;
				int startcolumn = ranges[i].startcolumn;
				int endlineno   = ranges[i].endlineno + diffLines;
				int endcolumn   = ranges[i].endcolumn;

				if(startlineno == lastReplaceLine)
					startcolumn += diffColumns;
				if(endlineno == lastReplaceLine)
					endcolumn += diffColumns;

				TextSpan changedSpan;
				if(buffer.ReplaceLines(startlineno, startcolumn, endlineno, endcolumn, 
									   ranges[i].replacementText.ptr, ranges[i].replacementText.ilength,
									   &changedSpan) != S_OK)
					return i;
				
				diffLines += (changedSpan.iEndLine - changedSpan.iStartLine) - (endlineno - startlineno);
				diffColumns = changedSpan.iEndIndex - endcolumn;
			}
		}
		return ranges.ilength;
	}
	
	LRESULT _DoFindNext(bool up)
	{
		IVsTextView view;
		scope(exit) release(view);
		if(IVsTextLines buffer = GetCurrentTextBuffer(&view))
		{
			_DialogToOptions();
			scope(exit) release(buffer);

			int startLine, startCol;
			int endLine, endCol;
			if(view)
				if(!up || view.GetSelection(&startLine, &startCol, &endLine, &endCol) != S_OK)
					view.GetCaretPos (&startLine, &startCol); // caret usually at end of selection
			buffer.GetLastLineIndex(&endLine, &endCol);
			try
			{
				int found;
				if(up)
				{
					if(startLine > 0 || startCol > 0)
						found = _ReplaceNextInSpan(buffer, view, -1, 0, 0, startLine, startCol);
					if(found == 0)
						found = _ReplaceNextInSpan(buffer, view, -1, 0, 0, endLine, endCol);
				}
				else
				{
					found = _ReplaceNextInSpan(buffer, view, 0, startLine, startCol, endLine, endCol);
					if(found == 0)
						if(startLine > 0 || startCol > 0)
							found = _ReplaceNextInSpan(buffer, view, 0, 0, 0, endLine, endCol);
				}
				if(found == 0)
				{
					string s = createPasteString(to!string(_wndFindText.getWText()));
					showStatusBarText("Token sequence not found: " ~ s);
				}
			}
			catch(Exception e)
			{
				showStatusBarText("Token replace: " ~ e.msg);
			}
		}
		return 0;
	}
	
	LRESULT _OnReplace()
	{
		IVsTextView view;
		scope(exit) release(view);
		if(IVsTextLines buffer = GetCurrentTextBuffer(&view))
		{
			_DialogToOptions();
			scope(exit) release(buffer);

			try
			{
				int startLine, startCol;
				int endLine, endCol;
				if(view && view.GetSelection(&startLine, &startCol, &endLine, &endCol) == S_OK)
					_ReplaceNextInSpan(buffer, view, 1, startLine, startCol, endLine, endCol);
				_DoFindNext(false);
			}
			catch(Exception e)
			{
				showStatusBarText("Token replace: " ~ e.msg);
			}
		}
		return 0;
	}

	LRESULT _OnReplaceAll()
	{
		IVsTextView view;
		scope(exit) release(view);
		if(IVsTextLines buffer = GetCurrentTextBuffer(&view))
		{
			_DialogToOptions();
			scope(exit) release(buffer);

			bool selOnly = (_wndLookIn.getSelection() == 1);
			int startLine, startCol;
			int endLine, endCol;
			if(!selOnly || !view || view.GetSelection(&startLine, &startCol, &endLine, &endCol) != S_OK)
				buffer.GetLastLineIndex(&endLine, &endCol);
			try
			{
				int found = _ReplaceNextInSpan(buffer, view, 2, startLine, startCol, endLine, endCol);
				if(found == 0)
				{
					string s = createPasteString(to!string(_wndFindText.getWText()));
					showStatusBarText("Token sequence not found: " ~ s);
				}
				else if(found == 1)
					showStatusBarText("1 token sequence replaced."w);
				else
					showStatusBarText(text(found, " token sequences replaced."));
			}
			catch(Exception e)
			{
				showStatusBarText("Token replace: " ~ e.msg);
			}
		}
		return 0;
	}
}
