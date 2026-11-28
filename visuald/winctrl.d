// This file is part of Visual D
//
// Visual D integrates the D programming language into Visual Studio
// Copyright (c) 2010 by Rainer Schuetze, All Rights Reserved
//
// Distributed under the Boost Software License, Version 1.0.
// See accompanying file LICENSE.txt or copy at http://www.boost.org/LICENSE_1_0.txt

module visuald.winctrl;

import visuald.windows;
import visuald.logutil;

import std.conv;
import std.utf;
import std.string;
import std.ascii;
import std.array;
import std.exception;
import std.algorithm;
import sdk.port.base;
import sdk.win32.prsht;
import sdk.win32.commctrl;
import sdk.vsi.vsshell110; // IVsUIShell5.ThemeWindow

private Widget[Widget] createdWindows; // collection of all windows with HWND to avoid garbage collection
alias AssociativeArray!(Widget, Widget) _wa1; // fully instantiate type info

private HINSTANCE hInst;
private HFONT winFont;

LOGFONTW dialogLogFont = { lfHeight : -9, lfCharSet : 1, lfFaceName : "Segoe UI" };

HFONT getDialogFont()
{
	if(winFont)
		return winFont;
	return newDialogFont();
}

int GetDesktopDPI()
{
	HWND hwnd = GetDesktopWindow();
	HDC hDDC = GetDC(hwnd);
	int dpi = GetDeviceCaps(hDDC, LOGPIXELSY);
	ReleaseDC(hwnd, hDDC);
	return dpi;
}

HFONT newDialogFont()
{
	// GetStockObject(DEFAULT_GUI_FONT);

	//int nHeight = -MulDiv(dialogFontSize, GetDesktopDPI(), 72);

	//winFont = CreateFontA(int cHeight, int cWidth, int cEscapement, int cOrientation, int cWeight, DWORD bItalic,
	//                      DWORD bUnderline, DWORD bStrikeOut, DWORD iCharSet, DWORD iOutPrecision, DWORD iClipPrecision,
	//                      DWORD iQuality, DWORD iPitchAndFamily, LPCSTR pszFaceName);

	winFont = CreateFontIndirectW(&dialogLogFont);
	assert(winFont);
	return winFont;
}

HFONT deleteDialogFont(HFONT font)
{
	if(font is null)
		return null;
	if(winFont is font)
		winFont = null;

	DeleteObject(font);
	return null;
}

void GetFontMetrics(HFONT font, out int fWidth, out int fHeight)
{
	HWND hwnd = GetDesktopWindow();
	HDC dc = GetDC(hwnd);
	SelectObject(dc, font);
	TEXTMETRIC tm;
	GetTextMetrics(dc, &tm);
	ReleaseDC(hwnd, dc);

	fHeight = tm.tmHeight;
	fWidth = tm.tmAveCharWidth;
}

// The shell sizes the windows it creates for tool window panes in physical pixels,
// and the dialog font it hands out is scaled for the display, while the layout
// metrics of the panes are written for 96 dpi.  Scale those metrics the same way,
// or the margins and gaps shrink to a couple of pixels on a high resolution screen.
// GetDpiForWindow is resolved at run time, as it is a Windows 10 entry point.
private alias GetDpiForWindowFunc = extern(Windows) uint function(HWND);
private GetDpiForWindowFunc getDpiForWindowFunc;

private GetDpiForWindowFunc getGetDpiForWindow()
{
	if(getDpiForWindowFunc is null)
		if(HMODULE mod = GetModuleHandleW("user32"w.ptr))
			getDpiForWindowFunc = cast(GetDpiForWindowFunc) GetProcAddress(mod, "GetDpiForWindow");
	return getDpiForWindowFunc;
}

// The dots per inch of the display a window is on, or of the desktop
int dpiForWindow(HWND hwnd)
{
	if(hwnd)
		if(auto getDpi = getGetDpiForWindow())
			if(uint dpi = getDpi(hwnd))
				return dpi;
	return GetDesktopDPI();
}

// A distance written for 96 dpi as the physical pixels of the display of hwnd
int scalePixels(HWND hwnd, int px)
{
	int dpi = dpiForWindow(hwnd);
	return dpi != 96 ? MulDiv(px, dpi, 96) : px;
}

// A distance written for 96 dpi for a window that does not exist yet, such as the
// default size of a tool window
int scaleSystemPixels(int px)
{
	int dpi = GetDesktopDPI();
	return dpi != 96 ? MulDiv(px, dpi, 96) : px;
}

/////////////////////////////////////////////////////////////////////////////
// Theme support.  The tool windows are plain Win32 dialogs, so they do not
// follow the color scheme of the IDE by themselves.  The shell is asked to
// theme their common controls (IVsUIShell5.ThemeWindow), and the package reads
// the colors of the current scheme from the shell (IVsUIShell2) and hands them
// to the widget layer.  Where the shell service is not available, the
// "DarkMode_*" theme classes of the Aero theme are applied instead.  The SDK
// headers have no uxtheme declarations, so the entry point is resolved at run
// time (uxtheme.dll is always loaded in a process using common controls v6).

private alias SetWindowThemeFunc = extern(Windows) int function(HWND, const(wchar)*, const(wchar)*);
private SetWindowThemeFunc setWindowThemeFunc;

private SetWindowThemeFunc getSetWindowTheme()
{
	if(setWindowThemeFunc is null)
		if(HMODULE mod = LoadLibraryW("uxtheme.dll"w.ptr))
			setWindowThemeFunc = cast(SetWindowThemeFunc) GetProcAddress(mod, "SetWindowTheme");
	return setWindowThemeFunc;
}

// The colors of the current color scheme as COLORREF (0x00BBGGRR), and the
// service that themes the common controls.  The package updates them at
// start-up and whenever the user changes the color scheme.
private COLORREF themeWindowColor; // tool window background
private COLORREF themeFieldColor;  // text fields
private COLORREF themeTextColor;   // text
private COLORREF themeFrameColor;  // outline of the text fields, 0 if unknown
private IVsUIShell5 themeShell;

// The outline the text fields should draw around themselves.  The edge of the
// common controls does not necessarily match the color scheme.
COLORREF fieldFrameColor()
{
	return themeFrameColor;
}

// The background of the alternating rows of a list view: a little lighter or
// darker than the color the list paints its rows with, so that the rows can be
// told apart in a dark color scheme too.
COLORREF alternateRowColor(COLORREF cr)
{
	int step = isDarkColor(cr) ? 0x10 : -0x10;
	int r = cast(int)((cr >> 16) & 0xff) + step;
	int g = cast(int)((cr >> 8) & 0xff) + step;
	int b = cast(int)(cr & 0xff) + step;
	r = r < 0 ? 0 : r > 0xff ? 0xff : r;
	g = g < 0 ? 0 : g > 0xff ? 0xff : g;
	b = b < 0 ? 0 : b > 0xff ? 0xff : b;
	return cast(COLORREF)((r << 16) | (g << 8) | b);
}

bool isDarkColor(COLORREF cr)
{
	// Same weighting as the well known luminance formula
	return (cr & 0xff) * 11 + ((cr >> 8) & 0xff) * 59 + ((cr >> 16) & 0xff) * 30 < 128 * 100;
}

// Themes a single window to match the current color scheme
private void themeWindow(HWND hwnd, bool dark)
{
	if(themeShell)
	{
		short applied; // VARIANT_BOOL is an alias for short
		if(SUCCEEDED(themeShell.ThemeWindow(hwnd, &applied)) && applied)
			return;
	}
	if(auto setTheme = getSetWindowTheme())
		setTheme(hwnd, dark ? "DarkMode_DarkTheme"w.ptr : null, null);
}

// Applies the current theme to all common controls of a window
void applyControlTheme(HWND hwnd, bool dark)
{
	for(HWND child = GetWindow(hwnd, GW_CHILD); child; child = GetWindow(child, GW_HWNDNEXT))
	{
		applyControlTheme(child, dark);
		themeWindow(child, dark);
	}
}

// Asks the text fields and list views of a window to draw their outline in the
// color of the current color scheme, and to do so again, for instance after the
// scheme of the IDE has changed.
void refreshFieldFrames(HWND hwnd)
{
	for(HWND child = GetWindow(hwnd, GW_CHILD); child; child = GetWindow(child, GW_HWNDNEXT))
	{
		refreshFieldFrames(child);
		Widget widget = Widget.fromHWND(child);
		if(Text text = cast(Text) widget)
		{
			text.paintFrame = true;
			RedrawWindow(child, null, null, RDW_FRAME | RDW_INVALIDATE | RDW_UPDATENOW);
		}
		else if(ListView list = cast(ListView) widget)
		{
			list.paintFrame = true;
			RedrawWindow(child, null, null, RDW_FRAME | RDW_INVALIDATE | RDW_UPDATENOW);
		}
	}
}

// Hands the colors of the current color scheme to the list views of a window.
// A list view paints its items itself rather than asking its parent for the
// colors, so it has to be told.
void refreshListColors(HWND hwnd, COLORREF bgColor, COLORREF foreColor)
{
	for(HWND child = GetWindow(hwnd, GW_CHILD); child; child = GetWindow(child, GW_HWNDNEXT))
	{
		refreshListColors(child, bgColor, foreColor);
		if(ListView list = cast(ListView) Widget.fromHWND(child))
			list.setThemeColors(bgColor, foreColor);
	}
}

// Draws the outline of an edit control in the color of the current color scheme.
// The edge of the common controls does not necessarily match the color scheme.
void paintFieldFrame(HWND hWnd)
{
	COLORREF cr = fieldFrameColor();
	if(!cr)
		return;
	HDC dc = GetWindowDC(hWnd);
	if(!dc)
		return;
	RECT rc;
	GetWindowRect(hWnd, &rc);
	HBRUSH br = CreateSolidBrush(cr);
	if(br)
	{
		RECT frame = { 0, 0, rc.right - rc.left, rc.bottom - rc.top };
		FrameRect(dc, &frame, br);
		DeleteObject(br);
	}
	ReleaseDC(hWnd, dc);
}

// The colors, brushes and message handling that let a window of the widget
// layer follow the color scheme of the IDE.  Dialogs use it for all their
// windows, plain windows only when the pane asks for it, so that eg. the
// property pages of Tools > Options keep the appearance of the operating system.
class WindowTheme
{
	HWND hwnd;

	bool darkMode;
	COLORREF bgColor;    // the color of the window itself
	COLORREF fieldColor; // the color of its text fields and lists
	COLORREF textColor;
	HBRUSH backbrush;
	HBRUSH fieldbrush;

	this(HWND hwnd)
	{
		this.hwnd = hwnd;
		bgColor    = cast(COLORREF) GetSysColor(COLOR_3DFACE);
		fieldColor = cast(COLORREF) GetSysColor(COLOR_WINDOW);
		textColor  = cast(COLORREF) GetSysColor(COLOR_WINDOWTEXT);
	}

	// Match the colors of the current Visual Studio color scheme, so that the
	// window does not stick out as a light gray rectangle in a dark IDE.
	void apply()
	{
		// If the package could not read the palette from the shell, eg. when the
		// window is used outside of Visual Studio, use the system colors instead.
		COLORREF windowColor = themeWindowColor ? themeWindowColor : cast(COLORREF) GetSysColor(COLOR_3DFACE);
		COLORREF editColor   = themeFieldColor  ? themeFieldColor  : cast(COLORREF) GetSysColor(COLOR_WINDOW);
		COLORREF foreColor   = themeTextColor   ? themeTextColor   : cast(COLORREF) GetSysColor(COLOR_WINDOWTEXT);

		darkMode   = isDarkColor(windowColor);
		bgColor    = windowColor;
		fieldColor = editColor;
		textColor  = foreColor;

		if(themeFrameColor is 0)
		{
			// The color scheme has no outline color of its own, such as when the
			// window is used outside of Visual Studio.  Use a lighter or darker
			// shade of the field color then.
			int step = darkMode ? 0x28 : -0x28;
			int r = cast(int)((editColor >> 16) & 0xff) + step;
			int g = cast(int)((editColor >> 8) & 0xff) + step;
			int b = cast(int)(editColor & 0xff) + step;
			r = r < 0 ? 0 : r > 0xff ? 0xff : r;
			g = g < 0 ? 0 : g > 0xff ? 0xff : g;
			b = b < 0 ? 0 : b > 0xff ? 0xff : b;
			themeFrameColor = cast(COLORREF)((r << 16) | (g << 8) | b);
		}

		if(backbrush)
			DeleteObject(backbrush);
		backbrush = CreateSolidBrush(bgColor);
		if(fieldbrush)
			DeleteObject(fieldbrush);
		fieldbrush = CreateSolidBrush(fieldColor);

		themeWindow(hwnd, darkMode);
		applyControlTheme(hwnd, darkMode);
		refreshFieldFrames(hwnd);
		refreshListColors(hwnd, fieldColor, textColor);
		.InvalidateRect(hwnd, null, TRUE);
	}

	// The message handling of the window that owns these colors.  It returns 0
	// when there is nothing to paint, so that the caller can fall back to the
	// colors of the operating system.
	LRESULT onEraseBkgnd(HWND hWnd, HDC dc)
	{
		if(!backbrush)
			return 0;
		RECT rc;
		.GetClientRect(hWnd, &rc);
		FillRect(dc, &rc, backbrush);
		return 1;
	}
	LRESULT onCtlColorStatic(HDC dc) // labels, check boxes, group boxes
	{
		if(!backbrush)
			return 0;
		SetTextColor(dc, textColor);
		SetBkColor(dc, bgColor);
		return cast(LRESULT) backbrush;
	}
	LRESULT onCtlColorEdit(HDC dc) // text fields and list boxes
	{
		if(!fieldbrush)
			return 0;
		SetTextColor(dc, textColor);
		SetBkColor(dc, fieldColor);
		return cast(LRESULT) fieldbrush;
	}

	void dispose()
	{
		if(backbrush)
			DeleteObject(backbrush);
		backbrush = null;
		if(fieldbrush)
			DeleteObject(fieldbrush);
		fieldbrush = null;
		hwnd = null;
	}
}

// The windows that follow the color scheme of the IDE, to update them whenever
// the user changes the scheme
private WindowTheme[] themedWindows;

private void removeThemedWindow(WindowTheme theme)
{
	for(int i = 0; i < themedWindows.length; i++)
		if(themedWindows[i] is theme)
		{
			themedWindows = themedWindows[0..i] ~ themedWindows[i+1..$];
			break;
		}
}

class Widget
{
	HWND hwnd;
	bool attached;

	Widget parent;
	Widget[] children;

	this()
	{
	}
	this(Widget p)
	{
		if(p)
			p.addChild(this);
	}

	bool createWidget(Widget parent, string classname, string text, uint style, uint exstyle, int id)
	{
		HWND parenthwnd = parent ? parent.hwnd : null;
		hwnd = CreateWindowExW(exstyle, toUTF16z(classname), toUTF16z(text), style,
					CW_USEDEFAULT, CW_USEDEFAULT, 10, 10,
					parenthwnd, cast(HMENU)id, hInst, null);
		assert(hwnd !is null, "Failed to create " ~ classname ~ " window");
		if(!hwnd)
			return false;

		SetWindowLongPtrA(hwnd, GWL_USERDATA, cast(size_t)cast(void*)this);
		return true;
	}

	void Dispose()
	{
		while(children.length)
		{
			Widget child = children[0];
			child.Dispose();
			delChild(child);
		}

		if(_tipWnd)
		{
			// The tooltip is owned by this window and would go with it, but do not
			// leave the handle behind for a window that gets reused.
			DestroyWindow(_tipWnd);
			_tipWnd = null;
		}

		if(hwnd)
		{
			if(!attached)
			{
				BOOL ok = DestroyWindow(hwnd);
				assert(ok);
			}
			hwnd = null;
		}
	}

	void addChild(Widget child)
	{
		children ~= child;
		child.parent = this;
	}

	void delChild(Widget child)
	{
		assert(child.parent is this);
		for(int i = 0; i < children.length; i++)
			if(children[i] is child)
			{
				children = children[0 .. i] ~ children[i+1 .. $];
				child.parent = null;
				break;
			}
	}

	// coordinates relative to parent (child window) or screen (top level window)
	bool getRect(ref int left, ref int top, ref int w, ref int h)
	{
		RECT r;
		if(!.GetWindowRect(hwnd, &r))
			return false;
		if(HWND ph = GetParent(hwnd))
		{
			RECT pr;
			if(!.GetWindowRect(ph, &pr))
				return false;
			r.left -= pr.left;
			r.right -= pr.left;
			r.top -= pr.top;
			r.bottom -= pr.top;
		}
		left = r.left;
		top = r.top;
		w = r.right - r.left;
		h = r.bottom - r.top;
		return true;
	}

	int getWidth()
	{
		RECT r;
		if(!.GetWindowRect(hwnd, &r))
			return 0;
		return r.right - r.left;
	}

	int getHeight()
	{
		RECT r;
		if(!.GetWindowRect(hwnd, &r))
			return 0;
		return r.bottom - r.top;
	}

	// coordinates relative to parent (child window) or screen (top level window)
	void setRect(int left, int top, int w, int h)
	{
		BOOL ok = MoveWindow(hwnd, left, top, w, h, true);
		assert(ok, "Failed to move window in setRect");
	}

	void setVisible(bool visible)
	{
		ShowWindow(hwnd, visible ? SW_SHOW : SW_HIDE); // ignore bool result
	}

	void setEnabled(bool enable)
	{
		EnableWindow(hwnd, enable);
	}

	void SetFocus()
	{
		.SetFocus(hwnd);
	}

	void SetRedraw(bool enable)
	{
		SendMessage(WM_SETREDRAW, enable);
	}

	LRESULT SendMessage(int msg, WPARAM wp = 0, LPARAM lp = 0)
	{
		return .SendMessage(hwnd, msg, wp, lp);
	}

	void InvalidateRect(RECT* r, bool erase)
	{
		.InvalidateRect(hwnd, r, erase);
	}

	string GetWindowText()
	{
		WCHAR[256] txt;
		int len = GetWindowTextW(hwnd, txt.ptr, txt.length);
		if(len < txt.length)
			return toUTF8(txt[0..len]);

		scope buffer = new wchar[len+1];
		len = GetWindowTextW(hwnd, buffer.ptr, len+1);
		return toUTF8(buffer[0..len]);
	}
	bool SetWindowText(string txt)
	{
		return SetWindowTextW(hwnd, toUTF16z(txt)) != 0;
	}
	uint getTextWidth(string text)
	{
		HANDLE dc = GetDC(hwnd);
		if (!dc)
			return 0;
		scope(exit) ReleaseDC(hwnd, dc);

		auto prevfont = cast(HFONT) SelectObject(dc, getDialogFont());
		if (prevfont == null)
			return 0;
		scope(exit) SelectObject(dc, prevfont);

		wstring wtext = to!wstring(text);
		SIZE size;
		if (GetTextExtentPoint32W(dc, wtext.ptr, cast(uint)wtext.length, &size) == 0)
			return 0;

		return size.cx;
	}

	bool GetWindowRect(RECT* r)
	{
		return .GetWindowRect(hwnd, r) != 0;
	}

	bool GetClientRect(RECT* r)
	{
		return .GetClientRect(hwnd, r) != 0;
	}

	bool ScreenToClient(POINT *lpPoint)
	{
		return .ScreenToClient(hwnd, lpPoint) != 0;
	}

	bool ScreenToClient(RECT *rect)
	{
		POINT pnt = { rect.left, rect.top };
		if (.ScreenToClient(hwnd, &pnt) == 0)
			return false;
		rect.right += pnt.x - rect.left;
		rect.bottom += pnt.y - rect.top;
		rect.left = pnt.x;
		rect.top = pnt.y;
		return true;
	}

	bool SetWindowPos(HWND hWndInsertAfter, int X, int Y, int cx, int cy, uint uFlags)
	{
		return .SetWindowPos(hwnd, hWndInsertAfter, X, Y, cx, cy, uFlags) != 0;
	}

	bool SetWindowPos(HWND hWndInsertAfter, RECT* r, uint uFlags)
	{
		return .SetWindowPos(hwnd, hWndInsertAfter, r.left, r.top, r.right - r.left, r.bottom - r.top, uFlags) != 0;
	}

	bool SetWindowStyle(int style)
	{
		return SetWindowLongA(hwnd, GWL_STYLE, style) != 0;
	}

	bool AddWindowStyle(int flag, int clear = 0)
	{
		DWORD style = GetWindowLongA(hwnd, GWL_STYLE);
		return SetWindowLongA(hwnd, GWL_STYLE, (style & ~clear) | flag) != 0;
	}

	bool DelWindowStyle(int flag)
	{
		DWORD style = GetWindowLongA(hwnd, GWL_STYLE);
		return SetWindowLongA(hwnd, GWL_STYLE, style & ~flag) != 0;
	}

	bool SetWindowExStyle(int style)
	{
		return SetWindowLongA(hwnd, GWL_EXSTYLE, style) != 0;
	}

	bool AddWindowExStyle(int flag, int clear = 0)
	{
		DWORD style = GetWindowLongA(hwnd, GWL_EXSTYLE);
		return SetWindowLongA(hwnd, GWL_EXSTYLE, (style & ~clear) | flag) != 0;
	}

	bool DelWindowExStyle(int flag)
	{
		DWORD style = GetWindowLongA(hwnd, GWL_EXSTYLE);
		return SetWindowLongA(hwnd, GWL_EXSTYLE, style & ~flag) != 0;
	}

	static Widget fromHWND(HWND hwnd)
	{
		return cast(Widget)cast(void*)GetWindowLongPtrA(hwnd, GWL_USERDATA);
	}

	// A hint shown while the mouse rests on the control.  The tooltip control
	// belongs to the window the control was created on and is set up with the
	// first hint given to one of its controls.  Returns the control, so that a
	// caller that keeps the widget can attach the hint in the same statement.
	Widget setTip(string text)
	{
		if(!hwnd || !text.length)
			return this;

		// The hints of all controls of a window are collected in a single tooltip
		// control, which also keeps the delay and the appearance consistent.
		Widget owner = parent ? parent : this;
		if(!owner._tipWnd && !owner.createTips())
			return this;

		TTTOOLINFOW ti;
		ti.cbSize = TTTOOLINFOW.sizeof;
		ti.uFlags = TTF_SUBCLASS | TTF_IDISHWND;
		ti.hwnd = owner.hwnd;
		ti.uId = cast(UINT_PTR)hwnd;
		ti.lpszText = owner._tipText(text).ptr;
		.SendMessageW(owner._tipWnd, TTM_ADDTOOLW, 0, cast(LPARAM)&ti);
		return this;
	}

	// The tooltip control that shows the hints of the controls of this window.
	// It is a popup owned by the window, so the system destroys it with it.
	private bool createTips()
	{
		_tipWnd = CreateWindowExW(WS_EX_TOOLWINDOW, TOOLTIPS_CLASSW, null,
			WS_POPUP | TTS_ALWAYSTIP | TTS_NOPREFIX | TTS_USEVISUALSTYLE,
			CW_USEDEFAULT, CW_USEDEFAULT, CW_USEDEFAULT, CW_USEDEFAULT,
			hwnd, null, hInst, null);
		if(!_tipWnd)
			return false;
		.SetWindowPos(_tipWnd, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE);
		return true;
	}

	// The text of a hint kept for the tooltip control, which refers to it rather
	// than copying it.  The strings live as long as the window does.
	private wchar[] _tipText(string text)
	{
		wchar[]* tip = text in _tipStrings;
		if(!tip)
		{
			wstring wtext = toUTF16(text) ~ '\0';
			_tipStrings[text] = cast(wchar[])wtext; // the array is freshly created and owned here
			tip = text in _tipStrings;
		}
		return *tip;
	}

	HWND _tipWnd;                // the tooltip control of the controls of this window
	wchar[][string] _tipStrings; // the hints of the controls, kept for the tooltip

	// Sets the colors of the current color scheme, which the package reads from
	// the shell, and the service that themes the common controls.  All windows
	// that follow the scheme are updated.
	static void setThemeColors(COLORREF windowColor, COLORREF fieldColor,
		COLORREF textColor, COLORREF frameColor, IVsUIShell5 shell)
	{
		if(windowColor == themeWindowColor && fieldColor == themeFieldColor &&
			textColor == themeTextColor && frameColor == themeFrameColor)
			return; // the colors have not changed, keep the interface we already have

		if(shell !is themeShell)
		{
			if(shell)
				shell.AddRef();
			if(themeShell)
				themeShell.Release();
			themeShell = shell;
		}
		themeWindowColor = windowColor;
		themeFieldColor  = fieldColor;
		themeTextColor   = textColor;
		themeFrameColor  = frameColor;

		foreach(theme; themedWindows)
			theme.apply();
	}

	static HINSTANCE getInstance() { return hInst; }

}

class Window : Widget
{
	static bool hasRegistered = false;
	static HBRUSH bgbrush;

	static void registerClass()
	{
		if(hasRegistered)
			return;
		hasRegistered = true;

		DWORD color = GetSysColor(COLOR_BTNFACE);
		bgbrush = CreateSolidBrush(color);

		WNDCLASSA wc;
		wc.lpszClassName = "VisualDWindow";
		wc.style = CS_OWNDC | CS_HREDRAW | CS_VREDRAW;
		wc.lpfnWndProc = &WinWindowProc;
		wc.hInstance = hInst;
		wc.hIcon = null; //DefaultWindowIcon.peer;
		//wc.hIconSm = DefaultWindowSmallIcon.peer;
		wc.hCursor = LoadCursorW(cast(HINSTANCE) null, IDC_ARROW);
		wc.hbrBackground = bgbrush;
		wc.lpszMenuName = null;
		wc.cbClsExtra = 0;
		wc.cbWndExtra = 0;
		ATOM atom = RegisterClassA(&wc);
		assert(atom);
	}
	static void unregisterClass()
	{
		if(!hasRegistered)
			return;
		hasRegistered = false;

		UnregisterClassA("VisualDWindow", hInst);
		if(bgbrush)
			DeleteObject(bgbrush);
		bgbrush = null;
	}

	this(in HWND h)
	{
		hwnd = cast(HWND) h; // we need to remove "const" from "in"
		attached = true;
		createdWindows[this] = this; // prevent garbage collection
	}
	this(Widget parent, string title = "", int id = 0)
	{
		registerClass();
		uint style = WS_VISIBLE;
		if(parent)
			style |= WS_CHILD;
		createWidget(parent, "VisualDWindow", title, style, 0, id);
		createdWindows[this] = this; // prevent garbage collection
		super(parent);
	}
	this(Widget parent, uint style, string title = "", int id = 0)
	{
		registerClass();
		createWidget(parent, "VisualDWindow", title, style, 0, id);
		createdWindows[this] = this; // prevent garbage collection
		super(parent);
	}

	override void Dispose()
	{
		stopWatchingSize();
		if(theme)
		{
			removeThemedWindow(theme);
			theme.dispose();
			theme = null;
		}
		if(backgroundBrush)
			DeleteObject(backgroundBrush);
		super.Dispose();
		createdWindows.remove(this);
	}

	void setBackground(DWORD col)
	{
		//if(backgroundBrush)
		//	DeleteObject(backgroundBrush);
		//backgroundBrush = CreateSolidBrush(col);
	}

	// Opts the window into the colors of the current color scheme of the IDE.
	// Not every window wants that: the property pages of Tools > Options, for
	// instance, keep the appearance of the operating system.
	void enableThemeColors()
	{
		if(!theme)
		{
			theme = new WindowTheme(hwnd);
			themedWindows ~= theme;
		}
		theme.apply();
	}

	// The shell resizes the parent window it creates for a tool window pane without
	// telling the pane, and its window procedure must not be replaced, so chain a
	// subclass procedure that reports size changes.  That lets the pane resize and
	// lay out its controls while the tool window is dragged, rather than only when
	// the shell gets around to dispatching messages to the pane.
	void watchSize(void delegate() onSize)
	{
		watchOnSize = onSize;
		if(!watchingSize && hwnd)
			watchingSize = SetWindowSubclass(hwnd, &WatchedWindowProc, kWatchSubclassId,
				cast(DWORD_PTR)cast(void*)this) != 0;
	}

	void stopWatchingSize()
	{
		watchOnSize = null;
		if(watchingSize && hwnd)
		{
			RemoveWindowSubclass(hwnd, &WatchedWindowProc, kWatchSubclassId);
			watchingSize = false;
		}
	}

	extern(Windows) static LRESULT WatchedWindowProc(HWND hWnd, uint uMsg, WPARAM wParam, LPARAM lParam,
		UINT_PTR uIdSubclass, DWORD_PTR dwRefData)
	{
		switch(uMsg)
		{
		case WM_SIZE:
			if(Window w = cast(Window)cast(void*)dwRefData)
				if(auto onSize = w.watchOnSize)
					onSize();
			break;

		case WM_NCDESTROY: // do not let the subclass outlive the window
			RemoveWindowSubclass(hWnd, &WatchedWindowProc, uIdSubclass);
			break;

		default:
			break;
		}
		return DefSubclassProc(hWnd, uMsg, wParam, lParam);
	}

	extern(Windows) static LRESULT WinWindowProc(HWND hWnd, uint uMsg, WPARAM wParam, LPARAM lParam)
	{
		if (Window win = cast(Window) fromHWND(hWnd))
			return win.WindowProc(hWnd,uMsg,wParam,lParam);
		return DefWindowProcA(hWnd, uMsg, wParam, lParam);
	}

	LRESULT WindowProc(HWND hWnd, uint uMsg, WPARAM wParam, LPARAM lParam)
	{
		switch (uMsg) {
		case WM_COMMAND:
			Widget c = fromHWND(cast(HWND)lParam);
			doCommand(c, LOWORD(wParam));
			break;

		case WM_ERASEBKGND:
			if(theme)
				if(LRESULT res = theme.onEraseBkgnd(hWnd, cast(HDC)wParam))
					return res;
			break;

		case WM_CTLCOLORBTN:
		case WM_CTLCOLORSTATIC:
			if(theme)
				if(LRESULT res = theme.onCtlColorStatic(cast(HDC)wParam))
					return res;
			HDC dc = cast(HDC)wParam;
			//SetTextColor(dc, 0xFF0000);
			SetBkColor(dc, GetSysColor(COLOR_BTNFACE));
			return cast(LRESULT)bgbrush;

		case WM_CTLCOLOREDIT:
		case WM_CTLCOLORLISTBOX:
			if(theme)
				if(LRESULT res = theme.onCtlColorEdit(cast(HDC)wParam))
					return res;
			break;

		case WM_CLOSE:
			// send close message to top level window
			// otherwise, only our embedded window is closed when pressing esc with the focus in the multi-line-edit
			if(HWND hnd = GetAncestor(hWnd, GA_ROOT))
				if(hnd != hwnd && hnd != hWnd)
					return SendMessageA(hnd, uMsg, wParam, lParam);
			break;

		case WM_DESTROY:
			if(destroyDelegate)
				destroyDelegate(this);
			break;

		case WM_NOTIFY:
			NMHDR* hdr = cast(NMHDR*) lParam;
			if(applyDelegate)
				if(hdr.code == PSN_APPLY)
					applyDelegate(this);

			switch(hdr.code)
			{
			case TCN_SELCHANGING:
				// Return FALSE to allow the selection to change.
				return FALSE;
			case TCN_SELCHANGE:
				if(auto tc = cast(TabControl) fromHWND(hdr.hwndFrom))
					tc.raiseWidget(tc.getCurSel());
				return FALSE;
			default:
				break;
			}
			break;

		default:
			break;
		}
		return DefWindowProcA(hWnd, uMsg, wParam, lParam);
	}

	void delegate(Widget w, int cmd) commandDelegate;
	void delegate(Widget w) destroyDelegate;
	void delegate(Widget w) applyDelegate;

	bool doCommand(Widget w, int cmd)
	{
		if(commandDelegate)
			commandDelegate(w, cmd);
		return true;
	}

	HANDLE backgroundBrush;
	WindowTheme theme; // the colors of the IDE color scheme, null if not used

	private enum UINT_PTR kWatchSubclassId = 0x5644; // 'VD'
	private bool watchingSize;
	private void delegate() watchOnSize;
}

class Dialog : Widget
{
	static bool hasRegistered = false;
	static HBRUSH bgbrush;

	static void registerClass()
	{
		if(hasRegistered)
			return;
		hasRegistered = true;

		DWORD color = GetSysColor(COLOR_BTNFACE);
		bgbrush = CreateSolidBrush(color);

		WNDCLASSA wc;
		wc.lpszClassName = "VisualDDialog";
		wc.style = CS_DBLCLKS | CS_SAVEBITS;
		wc.lpfnWndProc = &DlgWindowProc;
		wc.hInstance = hInst;
		wc.hIcon = null; //DefaultWindowIcon.peer;
		//wc.hIconSm = DefaultWindowSmallIcon.peer;
		wc.hCursor = LoadCursorW(cast(HINSTANCE) null, IDC_ARROW);
		wc.hbrBackground = bgbrush;
		wc.lpszMenuName = null;
		wc.cbClsExtra = 0;
		wc.cbWndExtra = DLGWINDOWEXTRA;
		ATOM atom = RegisterClassA(&wc);
		assert(atom);
	}
	static void unregisterClass()
	{
		if(!hasRegistered)
			return;
		hasRegistered = false;

		UnregisterClassA("VisualDDialog", hInst);
		if(bgbrush)
			DeleteObject(bgbrush);
		bgbrush = null;
	}

	extern(Windows) static LRESULT DlgWindowProc(HWND hWnd, uint uMsg, WPARAM wParam, LPARAM lParam)
	{
		if (Dialog dlg = cast(Dialog) fromHWND(hWnd))
			return dlg.WindowProc(hWnd,uMsg,wParam,lParam);
		return DefDlgProcA(hWnd, uMsg, wParam, lParam);
	}

	this(Widget parent, string text = "", int id = 0)
	{
		registerClass();
		HWND parenthwnd = parent ? parent.hwnd : null; // VisualDDialog
		createWidget(parent, "#32770", text, WS_CHILD | WS_VISIBLE | DS_3DLOOK | DS_CONTROL, 0, id);
		SendMessageA(hwnd, WM_SETFONT, cast(WPARAM)getDialogFont(), 0);
		// Subclass the dialog class.  The *Ptr* entry points must be used, as
		// SetWindowLongA would chop the 64 bit procedure address down to 32 bits.
		SetWindowLongPtrA(hwnd, GWL_WNDPROC, cast(LONG_PTR)cast(void*)&DlgWindowProc);

		theme = new WindowTheme(hwnd);
		themedWindows ~= theme;
		super(parent);
	}

	override void Dispose()
	{
		if(theme)
		{
			removeThemedWindow(theme);
			theme.dispose();
			theme = null;
		}
		super.Dispose();
	}

	// Match the colors of the current Visual Studio color scheme, so that the
	// tool windows do not stick out as light gray rectangles in a dark IDE.
	void applyTheme()
	{
		theme.apply();
	}

	LRESULT WindowProc(HWND hWnd, uint uMsg, WPARAM wParam, LPARAM lParam)
	{
		switch(uMsg)
		{
		case WM_ERASEBKGND:
			if(LRESULT res = theme.onEraseBkgnd(hWnd, cast(HDC)wParam))
				return res;
			break;

		case WM_CTLCOLORSTATIC: // labels, check boxes, group boxes
		case WM_CTLCOLORBTN:
			if(LRESULT res = theme.onCtlColorStatic(cast(HDC)wParam))
				return res;
			break;

		case WM_CTLCOLOREDIT:
		case WM_CTLCOLORLISTBOX:
			if(LRESULT res = theme.onCtlColorEdit(cast(HDC)wParam))
				return res;
			break;

		default:
			break;
		}
		return DefDlgProcA(hWnd, uMsg, wParam, lParam);
	}

	// The colors of the current color scheme, shared with the plain windows of
	// the widget layer
	WindowTheme theme;
}

class Label : Widget
{
	this(Widget parent, string text = "", int id = 0)
	{
		HWND parenthwnd = parent ? parent.hwnd : null;
		createWidget(parent, "STATIC", text, SS_LEFTNOWORDWRAP | WS_CHILD | WS_VISIBLE, 0, id);
		SendMessageA(hwnd, WM_SETFONT, cast(WPARAM)	getDialogFont(), 0);

		super(parent);
	}

	void setText(string str)
	{
		auto lines = std.string.splitLines(str);
		string newline = std.ascii.newline; // join no longer likes immutable seperator
		auto winstr = std.string.join(lines, newline);
		SendMessageW(hwnd, WM_SETTEXT, 0, cast(LPARAM)toUTF16z(winstr));
	}
}

class Text : Widget
{
	this(Widget parent, string text = "", int id = 0)
	{
		this(parent, text, id, ES_AUTOHSCROLL, WS_EX_STATICEDGE);
	}

	this(Widget parent, string text, int id, int style, int exstyle)
	{
		HWND parenthwnd = parent ? parent.hwnd : null;
		createWidget(parent, "EDIT", text, style | WS_CHILD | WS_VISIBLE | WS_TABSTOP, exstyle, id);
		SendMessageA(hwnd, WM_SETFONT, cast(WPARAM)getDialogFont(), 0);
		super(parent);

		baseProc = cast(WNDPROC)cast(void*)GetWindowLongPtrA(hwnd, GWL_WNDPROC);
		if(!editClassProc)
			editClassProc = baseProc;
		SetWindowLongPtrA(hwnd, GWL_WNDPROC, cast(LONG_PTR)cast(void*)&TextWindowProc);
	}

	extern(Windows) static LRESULT TextWindowProc(HWND hWnd, uint uMsg, WPARAM wParam, LPARAM lParam)
	{
		Text text = cast(Text) fromHWND(hWnd);
		WNDPROC proc = text ? text.baseProc : editClassProc;
		if(!proc)
			return DefWindowProcA(hWnd, uMsg, wParam, lParam);
		if(uMsg == WM_NCPAINT && text && text.paintFrame)
		{
			// The edge of the edit control does not follow the color scheme, so draw
			// an outline of our own over it.
			LRESULT res = CallWindowProcA(cast(FARPROC) proc, hWnd, uMsg, wParam, lParam);
			paintFieldFrame(hWnd);
			return res;
		}
		return CallWindowProcA(cast(FARPROC) proc, hWnd, uMsg, wParam, lParam);
	}

	WNDPROC baseProc;   // the window proc of the edit control we have subclassed
	bool paintFrame;    // set for the fields of a window that has a color scheme

	private static WNDPROC editClassProc; // the same proc for every edit control

	void setText(string str)
	{
		auto lines = std.string.splitLines(str);
		string newline = std.ascii.newline; // join no longer likes immutable seperator
		auto winstr = std.string.join(lines, newline);
		SendMessageW(hwnd, WM_SETTEXT, 0, cast(LPARAM)toUTF16z(winstr));
	}

	void setText(wstring str)
	{
		auto lines = std.string.splitLines(str);
		static if(__traits(compiles, std.string.join(lines, "\r\n")))
			auto winstr = std.string.join(lines, "\r\n") ~ "\0";
		else
		{
			wstring winstr;
			if(lines.length > 0)
				winstr = lines[0];
			for(int i = 1; i < lines.length; i++)
				winstr ~= "\r\n" ~ lines[i];
			winstr ~= "\0";
		}
		SendMessageW(hwnd, WM_SETTEXT, 0, cast(LPARAM)winstr.ptr);
	}

	string getText()
	{
		int len = cast(int)SendMessageW(hwnd, WM_GETTEXTLENGTH, 0, 0);
		scope buffer = new wchar[len+1];
		SendMessageW(hwnd, WM_GETTEXT, cast(WPARAM)(len+1), cast(LPARAM)buffer.ptr);
		string s = toUTF8(buffer[0..$-1]);
		s = replace(s, "\r", "");
		return s;
	}

	wstring getWText()
	{
		int len = cast(int)SendMessageW(hwnd, WM_GETTEXTLENGTH, 0, 0);
		auto buffer = new wchar[len+1];
		SendMessageW(hwnd, WM_GETTEXT, cast(WPARAM)(len+1), cast(LPARAM)buffer.ptr);
		buffer = replace(buffer, "\r", "");
		return assumeUnique(buffer[0..$-1]);
	}
}

class MultiLineText : Text
{
	this(Widget parent, string text = "", int id = 0, bool readonly = false)
	{
		scope lines = std.string.splitLines(text);
		string newline = std.ascii.newline;
		scope winstr = std.string.join(lines, newline);
		uint exstyle = /*WS_HSCROLL |*/ WS_VSCROLL | ES_WANTRETURN | ES_MULTILINE | ES_AUTOVSCROLL | ES_AUTOHSCROLL;
		if(readonly)
			exstyle = (exstyle & ~(WS_HSCROLL | ES_AUTOHSCROLL)) | ES_READONLY;
		// The same edge as the single line fields have
		super(parent, winstr, id, exstyle, WS_EX_STATICEDGE);

		defWndProc = cast(WNDPROC)cast(void*)GetWindowLongPtrA(hwnd, GWL_WNDPROC);
		SetWindowLongPtrA(hwnd, GWL_WNDPROC, cast(LONG_PTR)cast(void*)&MLTWindowProc);
	}

	extern(Windows) static LRESULT MLTWindowProc(HWND hWnd, uint uMsg, WPARAM wParam, LPARAM lParam)
	{
		if (MultiLineText mlt = cast(MultiLineText) fromHWND(hWnd))
			return mlt.WindowProc(hWnd,uMsg,wParam,lParam);
		return DefWindowProcA(hWnd, uMsg, wParam, lParam);
	}

	WNDPROC defWndProc;

	static HWND FindDialog(HWND hWnd)
	{
		while(hWnd && (GetWindowLongA(hWnd, GWL_STYLE) & (WS_POPUP | WS_SYSMENU)) == 0)
			hWnd = GetParent(hWnd);
		return hWnd;
	}

	LRESULT WindowProc(HWND hWnd, uint uMsg, WPARAM wParam, LPARAM lParam)
	{
		if(uMsg == WM_CHAR)
		{
			switch(wParam)
			{
				case VK_TAB:
					bool shift = (0x80 & GetKeyState(VK_SHIFT)) != 0;
					.SetFocus(GetNextDlgTabItem(FindDialog(hWnd), hWnd, shift));
					break;
				default:
					break;
			}
		}
		//return DefWindowProcA(hWnd, uMsg, wParam, lParam);
		return CallWindowProcA(cast(FARPROC) defWndProc, hWnd, uMsg, wParam, lParam);
	}
}

class ComboBox : Widget
{
	this(Widget parent, string[] texts, bool editable = true, int id = 0)
	{
		HWND parenthwnd = parent ? parent.hwnd : null;
		DWORD style = editable ? CBS_DROPDOWN | CBS_AUTOHSCROLL : CBS_DROPDOWNLIST;
		createWidget(parent, "COMBOBOX", "", style | WS_VSCROLL | WS_HSCROLL | WS_CHILD | WS_VISIBLE | WS_TABSTOP, 0, id);

		SendMessageA(hwnd, WM_SETFONT, cast(WPARAM)getDialogFont(), 0);
		foreach (s; texts)
			SendMessageW(hwnd, CB_ADDSTRING, 0, cast(LPARAM)toUTF16z(s));

		super(parent);
	}

	int findString(string s)
	{
		return cast(int)SendMessageW(hwnd, CB_FINDSTRING, 0, cast(LPARAM)toUTF16z(s));
	}
	int getSelection()
	{
		return cast(int)SendMessageA(hwnd, CB_GETCURSEL, 0, 0);
	}
	void setSelection(int n)
	{
		SendMessageA(hwnd, CB_SETCURSEL, n, 0);
	}
	void setSelection(string s)
	{
		SendMessageA(hwnd, CB_SELECTSTRING, 0, cast(LPARAM)toUTF16z(s));
	}
	string getText()
	{
		int len = cast(int)SendMessageW(hwnd, WM_GETTEXTLENGTH, 0, 0);
		scope buffer = new wchar[len+1];
		SendMessageW(hwnd, WM_GETTEXT, cast(WPARAM)(len+1), cast(LPARAM)buffer.ptr);
		return toUTF8(buffer[0..$-1]);
	}
	wstring getWText()
	{
		int len = cast(int)SendMessageW(hwnd, WM_GETTEXTLENGTH, 0, 0);
		scope buffer = new wchar[len+1];
		SendMessageW(hwnd, WM_GETTEXT, cast(WPARAM)(len+1), cast(LPARAM)buffer.ptr);
		return assumeUnique(buffer[0..$-1]);
	}
}

class ButtonBase : Widget
{
	this(Widget parent) { super(parent); }

	bool isChecked()
	{
		bool res = SendMessageA(hwnd, BM_GETCHECK, 0, 0) == BST_CHECKED;
		return res;
	}
	void setChecked(bool x)
	{
		SendMessageA(hwnd, BM_SETCHECK, x ? BST_CHECKED : BST_UNCHECKED, 0);
	}
}

class CheckBox : ButtonBase
{
	this(Widget parent, string intext, int id = 0)
	{
		HWND parenthwnd = parent ? parent.hwnd : null;
		createWidget(parent, "BUTTON", intext, BS_AUTOCHECKBOX | WS_CHILD | WS_VISIBLE | WS_TABSTOP, 0, id);
		SendMessageA(hwnd, WM_SETFONT, cast(WPARAM)getDialogFont(), 0);
		super(parent);
	}
}

class Button : ButtonBase
{
	this(Widget parent, string intext, int id = 0)
	{
		HWND parenthwnd = parent ? parent.hwnd : null;
		createWidget(parent, "BUTTON", intext, BS_PUSHBUTTON | WS_CHILD | WS_VISIBLE | WS_TABSTOP, 0, id);
		SendMessageA(hwnd, WM_SETFONT, cast(WPARAM)getDialogFont(), 0);
		super(parent);
	}
}

class Frame : ButtonBase
{
	this(Widget parent, string intext = "", int id = 0)
	{
		HWND parenthwnd = parent ? parent.hwnd : null;
		createWidget(parent, "BUTTON", intext, BS_GROUPBOX | WS_CHILD | WS_VISIBLE, 0, id);
		SendMessageA(hwnd, WM_SETFONT, cast(WPARAM)getDialogFont(), 0);
		super(parent);
	}
}

class ToolBar : Widget
{
	this(Widget parent, uint style, uint exstyle, int id = 0)
	{
		HWND parenthwnd = parent ? parent.hwnd : null;
		createWidget(parent, TOOLBARCLASSNAMEA, "", style | WS_CHILD | WS_VISIBLE, exstyle, id);
		super(parent);
	}

	bool EnableCheckButton(uint id, bool enable, bool check)
	{
		TBBUTTONINFO tbi;
		tbi.cbSize = TBBUTTONINFO.sizeof;
		tbi.dwMask = TBIF_STATE;
		tbi.fsState = (enable ? TBSTATE_ENABLED : 0)
		            | (check  ? TBSTATE_CHECKED : 0);

		return .SendMessage(hwnd, TB_SETBUTTONINFO, id, cast(LPARAM)&tbi) != 0;
	}

	// The hint shown while the mouse rests on a button is asked for by command
	// id, so that it can follow the state of the window.  The toolbar has to be
	// created with the TBSTYLE_TOOLTIPS style, and the window hosting it has to
	// pass its tooltip notifications to onTipNotify.
	ToolBar setTipProvider(string delegate(int id) provider)
	{
		_tipProvider = provider;
		return this;
	}

	// The tooltip of a toolbar is a control of its own that asks the hosting
	// window for the text of the button under the mouse.  Handles the two
	// notification codes the common controls use for the request, and reports
	// whether the hint of one of our buttons was shown.
	bool onTipNotify(NMHDR* nmhdr)
	{
		int id;
		wchar** dest;
		int avail;

		if(nmhdr.code == TBN_GETDISPINFOW)
		{
			NMTBDISPINFOW* info = cast(NMTBDISPINFOW*)nmhdr;
			id = info.idCommand;
			dest = &info.pszText;
			avail = info.cchText;
		}
		else if(nmhdr.code == TTN_GETDISPINFOW)
		{
			// The toolbar forwards the request of its tooltip control and passes the
			// command id of the button in the lParam of the notification.
			NMTTDISPINFOW* info = cast(NMTTDISPINFOW*)nmhdr;
			id = cast(int)cast(INT_PTR)info.lParam;
			dest = &info.lpszText;
			avail = 0;
		}
		else
			return false;

		if(!_tipProvider)
			return false;
		string text = _tipProvider(id);
		if(!text.length)
			return false;
		wstring wtext = toUTF16(text) ~ '\0';
		wchar[] tip = cast(wchar[])wtext; // the array is freshly created and owned here

		if(avail > 0)
		{
			// The sender has given us a buffer of a known size to fill
			int cnt = tip.length < avail - 1 ? cast(int)tip.length : avail - 1;
			(*dest)[0 .. cnt] = tip[0 .. cnt];
			(*dest)[cnt] = 0;
		}
		else
		{
			// The tooltip control refers to the text instead of copying it, so the
			// toolbar keeps it alive.
			_tipTexts[id] = tip;
			*dest = _tipTexts[id].ptr;
		}
		return true;
	}

	string delegate(int id) _tipProvider;
	wchar[][int] _tipTexts; // the hints handed out by pointer
}

class ListView : Widget
{
	this(Widget parent, uint style, uint exstyle, int id = 0)
	{
		HWND parenthwnd = parent ? parent.hwnd : null;
		createWidget(parent, "SysListView32", "", style | WS_CHILD | WS_VISIBLE | WS_TABSTOP, exstyle, id);
		// Subclass the list view to let it draw its border in the color of the
		// current color scheme, see ListViewWindowProc.  The *Ptr* entry points
		// must be used, as SetWindowLongA would chop the 64 bit address down to
		// 32 bits.
		baseProc = cast(WNDPROC)cast(void*)GetWindowLongPtrA(hwnd, GWL_WNDPROC);
		if(!listClassProc)
			listClassProc = baseProc;
		SetWindowLongPtrA(hwnd, GWL_WNDPROC, cast(LONG_PTR)cast(void*)&ListViewWindowProc);
		super(parent);
	}

	extern(Windows) static LRESULT ListViewWindowProc(HWND hWnd, uint uMsg, WPARAM wParam, LPARAM lParam)
	{
		ListView list = cast(ListView) Widget.fromHWND(hWnd);
		WNDPROC proc = list ? list.baseProc : listClassProc;
		if(proc is null)
			return DefWindowProcA(hWnd, uMsg, wParam, lParam);
		LRESULT res = CallWindowProcA(cast(FARPROC) proc, hWnd, uMsg, wParam, lParam);
		if(uMsg == WM_NCPAINT && list && list.paintFrame)
			paintFieldFrame(hWnd); // the border of the control does not match the color scheme
		return res;
	}

	// The colors of the current color scheme.  A list view paints its items
	// itself rather than asking its parent for the colors, so it has to be told.
	void setThemeColors(COLORREF bgColor, COLORREF foreColor)
	{
		.SendMessage(hwnd, LVM_SETBKCOLOR, 0, cast(LPARAM)bgColor);
		.SendMessage(hwnd, LVM_SETTEXTBKCOLOR, 0, cast(LPARAM)bgColor);
		.SendMessage(hwnd, LVM_SETTEXTCOLOR, 0, cast(LPARAM)foreColor);
		.RedrawWindow(hwnd, null, null, RDW_INVALIDATE | RDW_ALLCHILDREN);
	}

	WNDPROC baseProc;   // the window proc of the list view we have subclassed
	bool paintFrame;    // draw the outline in the color of the current scheme
	private static WNDPROC listClassProc; // the same proc for every list view

	int SendItemMessage(uint msg, ref LVITEM lvi)
	{
		return cast(int).SendMessage(hwnd, msg, 0, cast(LPARAM)&lvi);
	}
}

class TabControl : Widget
{
	this(Widget parent, string[] tabs, uint style = 0, uint exstyle = 0, int id = 0)
	{
		HWND parenthwnd = parent ? parent.hwnd : null;
		createWidget(parent, "SysTabControl32", "", style | WS_CHILD | WS_VISIBLE | WS_TABSTOP, exstyle, id);
		SendMessageA(hwnd, WM_SETFONT, cast(WPARAM)getDialogFont(), 0);
		super(parent);
		foreach(i, t; tabs)
		{
			TCITEM item;
			item.mask = TCIF_TEXT;
			item.iImage = -1;
			item.pszText = cast(wchar*)toUTF16z(t);
			SendMessageW(hwnd, TCM_INSERTITEMW, i, cast(LPARAM)&item);
			auto p = new Window(parent);
			pages ~= p;
		}
		raiseWidget(0);
	}

	override bool SetWindowPos(HWND hWndInsertAfter, int X, int Y, int cx, int cy, uint uFlags)
	{
		if(!super.SetWindowPos(hWndInsertAfter, X, Y, cx, cy, uFlags))
			return false;
		if(uFlags & SWP_NOSIZE)
			return false;
		setPageSize(X, Y, cx, cy);
		return true;
	}

	void setPageSize(int X, int Y, int cx, int cy)
	{
		RECT r;
		r.left = X;
		r.right = X + cx;
		r.top = Y;
		r.bottom = Y + cy;
		SendMessage(TCM_ADJUSTRECT, false, cast(LPARAM)&r);

		foreach(p; pages)
			p.SetWindowPos(null, &r, SWP_NOZORDER | SWP_NOACTIVATE);
	}

	void setHeaderSize(int X, int Y, int cx, int cy)
	{
		RECT r;
		r.left = X;
		r.right = X + cx;
		r.top = Y;
		r.bottom = Y + cy;
		SendMessage(TCM_ADJUSTRECT, false, cast(LPARAM)&r);

		super.setRect(X, Y, cx, r.top - Y);
	}

	override void setRect(int left, int top, int w, int h)
	{
		setHeaderSize(left, top, w, h);
		setPageSize(left, top, w, h);
	}

	override bool GetWindowRect(RECT* rect)
	{
		if(!super.GetWindowRect(rect))
			return false;
		if(!pages.empty)
		{
			RECT pr;
			if (!pages[0].GetWindowRect(&pr))
				return false;
			rect.bottom = pr.bottom;
		}
		return true;
	}

	// space for header and footer
	int getFrameHeight()
	{
		RECT r;
		r.left = 0;
		r.right = 100;
		r.top = 0;
		r.bottom = 100;
		SendMessage(TCM_ADJUSTRECT, false, cast(LPARAM)&r);
		return r.top + (100 - r.bottom);
	}

	int getCurSel()
	{
		return cast(int)SendMessage(TCM_GETCURSEL, 0, 0);
	}

	void raiseWidget(size_t idx)
	{
		foreach(i, p; pages)
			p.setVisible(i == idx);
	}

	Widget[] pages;
}

int PopupContextMenu(HWND hwnd, POINT pt, wstring[] entries, int check = -1, int presel = -1)
{
	HMENU hmnu = CreatePopupMenu();
	if(!hmnu)
		return -1;
	scope(exit) DestroyMenu(hmnu);

	MENUITEMINFO mii;
	mii.cbSize = mii.sizeof;
	mii.fMask = MIIM_FTYPE | MIIM_ID | MIIM_STATE | MIIM_STRING;
	mii.fType = MFT_STRING;

	wchar*[] entriesz;
	for (int i = 0; i < entries.length; i++)
	{
		mii.fState = (i == check ? MFS_CHECKED : 0) | (i == presel ? MFS_DEFAULT : 0);

		wchar* pz = cast(wchar*) (entries[i] ~ '\0').ptr;
		entriesz ~= pz;
		mii.wID = i + 1;
		mii.dwTypeData = pz;
		if(!InsertMenuItem(hmnu, cast(UINT)i + 1, TRUE, &mii))
			return -1;
	}

	UINT uiCmd = TrackPopupMenuEx(hmnu, TPM_RETURNCMD | TPM_NONOTIFY | TPM_HORIZONTAL | TPM_TOPALIGN | TPM_LEFTALIGN, pt.x, pt.y, hwnd, null);
	if (uiCmd)
		return uiCmd - 1;

	HRESULT hr = HResultFromLastError();
	return -1;
}

struct Attachment
{
	// specify the fraction that the control receives from a size change
	short hdiv;
	short left;  // left edge will receive left/hdiv of change
	short right;
	short vdiv;
	short top;
	short bottom;
}

enum kAttachNone      = Attachment(1, 0, 0, 1, 0, 0);
enum kAttachLeftRight = Attachment(1, 0, 1, 1, 0, 0);
enum kAttachRight     = Attachment(1, 1, 1, 1, 0, 0);
enum kAttachTopBottom = Attachment(1, 0, 0, 1, 0, 1);
enum kAttachBottom    = Attachment(1, 0, 0, 1, 1, 1);
enum kAttachAll       = Attachment(1, 0, 1, 1, 0, 1);

struct AttachData
{
	Attachment att;
	short initleft;   // initial rect of child window relative to parent
	short initright;
	short inittop;
	short initbottom;
	short initwidth;  // initial parent width
	short initheight; // initial parent height

	bool initFromWidget(Widget w)
	{
		RECT r, pr;
		if (!w.GetWindowRect(&r))
			return false;
		if (!w.parent || !w.parent.GetWindowRect(&pr))
			return false;

		initwidth  = cast(short) (pr.right - pr.left);
		initheight = cast(short) (pr.bottom - pr.top);
		initleft   = cast(short) (r.left - pr.left);
		initright  = cast(short) (r.right - pr.left);
		inittop    = cast(short) (r.top - pr.top);
		initbottom = cast(short) (r.bottom - pr.top);

		//logCall("initFromWidget(", w, ":", cast(void*)w, ") = w:", initwidth, " h:", initheight, " l:", initleft, " r:", initright, " t:", inittop, " b:", initbottom);
		return true;
	}

	bool resizeWidget(Widget w)
	{
		RECT pr;
		if (!w.parent || !w.parent.GetWindowRect(&pr))
			return false;

		int dx      = pr.right  - pr.left - initwidth;
		int dy      = pr.bottom - pr.top  - initheight;
		int hdiv    = max(1, att.hdiv);
		int vdiv    = max(1, att.vdiv);

		int nleft   = initleft   + dx * att.left   / hdiv;
		int nright  = initright  + dx * att.right  / hdiv;
		int ntop    = inittop    + dy * att.top    / vdiv;
		int nbottom = initbottom + dy * att.bottom / vdiv;

		//logCall("resizeWidget(", w, ":", cast(void*)w, ") to [l:", nleft, " t:", ntop, " w:", nright - nleft, " h:", nbottom - ntop, "]");

		w.setRect(nleft, ntop, nright - nleft, nbottom - ntop);
		return true;
	}
}

bool initWinControls(HINSTANCE inst)
{
	hInst = inst;
	Window.registerClass();
	Dialog.registerClass();
	return true;
}

bool exitWinControls(HINSTANCE inst)
{
	Window.unregisterClass();
	Dialog.unregisterClass();
	return true;
}
