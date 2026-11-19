using Microsoft.VisualStudio.Search.Data;
using System;
using System.Collections.Generic;
using System.ComponentModel.Composition;
using System.Diagnostics;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;

namespace vdext17
{
    // Visual Studio 2022 replaced the legacy NavigateTo extension point (the
    // INavigateToItemProviderFactory export of vdext15.dll, used by Visual Studio
    // 2017 - 2019) with the search platform that backs the "Code Search" windows
    // opened by Ctrl+T and Ctrl+,. vdext17 is installed only for the versions that
    // provide that platform.
    //
    // The Name attribute is not optional: the search platform collects the providers in a
    // dictionary keyed by IOrderable.Name, so a provider that does not provide a name is
    // dropped before CreateItemsSource is ever called.
    //
    // The results themselves are collected by visuald.dll, which owns the solution tree
    // and the symbol tables read from the DMD front end. SearchHelper describes how the
    // requests get to the UI thread of that package.
    [Export(typeof(ISearchItemsSourceProvider))]
    [Microsoft.VisualStudio.Utilities.Name("Visual D Code Search")]
    [ProducesResultType(CodeSearchResultType.File)]
    [ProducesResultType(CodeSearchResultType.Module)]
    [ProducesResultType(CodeSearchResultType.Class)]
    [ProducesResultType(CodeSearchResultType.Structure)]
    [ProducesResultType(CodeSearchResultType.Interface)]
    [ProducesResultType(CodeSearchResultType.Enum)]
    [ProducesResultType(CodeSearchResultType.EnumItem)]
    [ProducesResultType(CodeSearchResultType.Constant)]
    [ProducesResultType(CodeSearchResultType.Field)]
    [ProducesResultType(CodeSearchResultType.Method)]
    [ProducesResultType(CodeSearchResultType.OtherSymbol)]
    internal sealed class DSearchItemsSourceProvider
        : ISearchItemsSourceProvider
    {
        public ISearchItemsSource CreateItemsSource()
        {
            return new DSearchItemsSource();
        }
    }

    internal sealed class DSearchItemsSource
        : SearchItemsSourceBase
    {
        // The search pane of Visual D lists everything that matches, but the Code
        // Search window truncates the results of a single provider anyway.
        const int MaxResults = 200;

        readonly Dictionary<string, DSearchItem> _items = new Dictionary<string, DSearchItem>();
        // The ids are handed out in increasing order, so the queue always knows which of
        // the results in the table are the oldest ones.
        readonly Queue<string> _ids = new Queue<string>();
        readonly DSearchResultViewFactory _viewFactory;
        int _nextId;

        // A result has to stay in the table for as long as the Code Search window can
        // show it. The window keeps the results of the searches of a session, and the
        // view of a result is created when its container is measured, which can happen
        // after a later search has already replaced the list.
        const int MaxTrackedResults = 8000;
        const int TrimResults = 2000;

        public DSearchItemsSource()
        {
            _viewFactory = new DSearchResultViewFactory(this);
        }

        public override Task PerformSearchAsync(
            ISearchQuery query,
            ISearchCallback callback,
            CancellationToken token)
        {
            string pattern = query != null ? query.QueryString : null;
            if (string.IsNullOrEmpty(pattern) || callback == null || token.IsCancellationRequested)
                return Task.CompletedTask;

            // The request is answered by the UI thread of the Visual D package and
            // blocks until that thread has collected the results, so it must not run
            // on the thread the search platform called us on.
            return Task.Run(delegate
            {
                try
                {
                    string results;
                    if (SearchHelper.Search(pattern, SearchHelper.FlagsFiles, MaxResults, out results))
                        AddResults(results, callback);

                    if (!token.IsCancellationRequested &&
                        SearchHelper.Search(pattern, SearchHelper.FlagsSymbols, MaxResults, out results))
                        AddResults(results, callback);
                }
                catch (Exception ex)
                {
                    Debug.WriteLine("Visual D code search failed: " + ex);
                }
            }, token);
        }

        public override void InvokeResult(string resultId)
        {
            DSearchItem item = FindItem(resultId);
            if (item == null)
                return;

            try
            {
                // Line is -1 for items without a position. The scope of a symbol is
                // needed to open library files that share their path with a file of
                // the solution.
                SearchHelper.Open(item.Path, item.Line, item.IsFile ? null : item.Scope);
            }
            catch (Exception ex)
            {
                Debug.WriteLine("Visual D code search could not open " + item.Path + ": " + ex);
            }
        }

        public override Task<bool> IsResultApplicableAsync(
            string resultId,
            CancellationToken token)
        {
            return Task.FromResult(FindItem(resultId) != null);
        }

        // The platform calls this when a result is about to be displayed and dereferences
        // what it gets back without checking it, so a null view takes devenv down with a
        // NullReferenceException while the result list is measured. The item is normally
        // still in the table; if it has been trimmed away, the text the platform handed
        // along is enough to describe the result, which can then no longer be invoked.
        internal SearchResultViewBase CreateView(SearchResult searchResult)
        {
            string resultId = searchResult != null ? searchResult.ResultId : null;
            DSearchItem item = FindItem(resultId);
            if (item == null)
                item = DescribeResult(searchResult);

            return new DSearchResultView(this, resultId, item);
        }

        static DSearchItem DescribeResult(SearchResult searchResult)
        {
            DSearchItem item = new DSearchItem();
            if (searchResult != null)
            {
                item.Name = searchResult.PrimarySortText ?? string.Empty;
                item.ResultType = searchResult.ResultType ?? CodeSearchResultType.OtherSymbol;
                item.Kind = searchResult.ResultType == CodeSearchResultType.File ?
                    "file" : string.Empty;
                item.Scope = searchResult.SecondarySortText ?? string.Empty;
            }
            return item;
        }

        // visuald.dll reports one record per line, the fields separated by tabs:
        // name, kind, filename, line, type, scope.
        void AddResults(string results, ISearchCallback callback)
        {
            if (string.IsNullOrEmpty(results))
                return;

            foreach (string record in results.Split('\n'))
            {
                string[] fields = record.Split('\t');
                if (fields.Length < 6 || fields[0].Length == 0)
                    continue;

                DSearchItem item = new DSearchItem();
                item.Name = fields[0];
                item.Kind = fields[1];
                item.ResultType = DSearchItem.MapResultType(fields[1]);
                item.Path = fields[2];
                int line;
                item.Line = int.TryParse(fields[3], NumberStyles.AllowLeadingSign,
                    CultureInfo.InvariantCulture, out line) ? line : -1;
                item.Type = fields[4];
                item.Scope = fields[5];

                string id;
                lock (_items)
                {
                    _nextId++;
                    id = "d:" + _nextId.ToString(CultureInfo.InvariantCulture);
                    _items[id] = item;
                    _ids.Enqueue(id);

                    // The table must not grow without bound, but dropping all of it
                    // would also drop the results that are still on screen.
                    if (_ids.Count > MaxTrackedResults)
                        for (int i = 0; i < TrimResults && _ids.Count > 0; i++)
                            _items.Remove(_ids.Dequeue());
                }

                // The pattern search flags make the Code Search window highlight the
                // parts of the texts it matched, and the ids carry no name of their own.
                callback.AddItem(new SearchResult(id, _viewFactory, item.ResultType,
                    item.Name, item.SecondaryText, 0,
                    SearchResultFlags.ResultIdHasNoPii |
                    SearchResultFlags.PrimaryIsPatternSearch |
                    SearchResultFlags.SecondaryIsPatternSearch));
            }
        }

        DSearchItem FindItem(string resultId)
        {
            if (string.IsNullOrEmpty(resultId))
                return null;

            lock (_items)
            {
                DSearchItem item;
                return _items.TryGetValue(resultId, out item) ? item : null;
            }
        }
    }

    internal sealed class DSearchItem
    {
        public string Name = string.Empty;
        public string Kind = string.Empty;
        public string Path = string.Empty;
        public string Type = string.Empty;
        public string Scope = string.Empty;
        public int Line = -1;

        public bool IsFile
        {
            get { return Kind == "file"; }
        }

        public string ResultType = CodeSearchResultType.OtherSymbol;

        // The kinds are the ones the DMD front end reports in its JSON output.
        public static string MapResultType(string kind)
        {
            switch (kind)
            {
                case "file":
                    return CodeSearchResultType.File;
                case "module":
                case "package":
                case "namespace":
                    return CodeSearchResultType.Module;
                case "class":
                    return CodeSearchResultType.Class;
                case "interface":
                    return CodeSearchResultType.Interface;
                case "struct":
                case "union":
                    return CodeSearchResultType.Structure;
                case "enum":
                    return CodeSearchResultType.Enum;
                case "enum member":
                    return CodeSearchResultType.EnumItem;
                case "manifest constant":
                case "value":
                    return CodeSearchResultType.Constant;
                case "variable":
                case "field":
                    return CodeSearchResultType.Field;
                case "function":
                case "function decl":
                case "this":
                case "constructor":
                case "destructor":
                case "allocator":
                    return CodeSearchResultType.Method;
                default:
                    return CodeSearchResultType.OtherSymbol;
            }
        }

        public string SecondaryText
        {
            get
            {
                if (!IsFile && Scope.Length > 0)
                    return Scope;
                return Path;
            }
        }
    }

    internal sealed class DSearchResultViewFactory
        : ISearchResultViewFactory
    {
        readonly DSearchItemsSource _source;

        public DSearchResultViewFactory(DSearchItemsSource source)
        {
            _source = source;
        }

        public SearchResultViewBase CreateSearchResultView(SearchResult searchResult)
        {
            return _source.CreateView(searchResult);
        }

        public Task<IReadOnlyList<SearchResultPreviewPanelBase>> GetPreviewPanelsAsync(
            SearchResult searchResult,
            SearchResultViewBase searchResultView)
        {
            // Visual D has no preview for its results. The task result must not be null,
            // because the platform hands it straight to the preview pane.
            return Task.FromResult<IReadOnlyList<SearchResultPreviewPanelBase>>(
                new SearchResultPreviewPanelBase[0]);
        }
    }

    internal sealed class DSearchResultView
        : CodeSearchResultViewBase
    {
        readonly DSearchItemsSource _source;
        readonly string _resultId;

        public DSearchResultView(DSearchItemsSource source, string resultId, DSearchItem item)
            : base(item.Name, item.IsFile ? string.Empty :
                (item.Scope.Length > 0 ? item.Scope : item.Type))
        {
            _source = source;
            _resultId = resultId;
            FileLocation = (HighlightedText)item.Path;
        }

        public override void Invoke(CancellationToken cancellationToken)
        {
            _source.InvokeResult(_resultId);
        }
    }

    // visuald.dll collects the search results because it owns the solution tree and
    // the symbol tables built from the DMD front end. Both may only be accessed from
    // the UI thread of the Visual D package, so requests are sent as WM_COPYDATA to a
    // message only window that the package creates when it gets loaded, and are
    // answered synchronously. If the package is not loaded, no window is found and the
    // search simply returns nothing.
    //
    // The window class name, the message, the dwData values and the layout of
    // SearchHelperRequest are the contract with the search helper in
    // visuald\searchsymbol.d.
    static class SearchHelper
    {
        public const uint FlagsFiles = 1 << 0;        // search solution files
        public const uint FlagsWholeWord = 1 << 1;
        public const uint FlagsCaseSensitive = 1 << 2;
        public const uint FlagsRegExp = 1 << 3;

        public const uint FlagsSymbols = 0;

        const uint WM_COPYDATA = 0x004A;
        const string WindowClassName = "VisualDSearchHelper";

        // dwData of the request, which also determines the message result:
        // RequestSearch - the result is a BSTR allocated by visuald.dll, or NULL
        //                 if there are no results
        // RequestOpen   - the result is an HRESULT
        const uint RequestSearch = 1;
        const uint RequestOpen = 2;

        const uint SMTO_ABORTIFHUNG = 0x0002;
        const int RequestTimeout = 8000;

        static readonly IntPtr HWND_MESSAGE = new IntPtr(-3);
        static readonly int ProcessId = Process.GetCurrentProcess().Id;
        static readonly object Lock = new object();

        static IntPtr _window;

        public static bool Search(string pattern, uint flags, int maxResults, out string results)
        {
            results = null;

            int size;
            IntPtr block = BuildRequest(RequestSearch, pattern, null, null, flags, 0, maxResults, out size);

            IntPtr reply;
            if (!TryRequest(block, size, RequestSearch, out reply))
                return false;

            results = TakeBSTR(reply);
            return true;
        }

        public static bool Open(string path, int line, string scope)
        {
            int size;
            IntPtr block = BuildRequest(RequestOpen, null, path, scope, 0, line, 0, out size);

            IntPtr reply;
            if (!TryRequest(block, size, RequestOpen, out reply))
                return false;

            return unchecked((int)reply.ToInt64()) == 0; // S_OK
        }

        // Sends the request and waits for the UI thread of Visual D to answer it.
        // The block is allocated by the caller and is freed once the request has
        // been delivered.
        static bool TryRequest(IntPtr block, int size, uint kind, out IntPtr reply)
        {
            reply = IntPtr.Zero;

            IntPtr window = GetWindow();
            if (window == IntPtr.Zero)
            {
                Marshal.FreeHGlobal(block);
                return false;
            }

            COPYDATASTRUCT data = new COPYDATASTRUCT();
            data.dwData = new IntPtr(kind);
            data.cbData = size;
            data.lpData = block;

            IntPtr header = Marshal.AllocHGlobal(Marshal.SizeOf(typeof(COPYDATASTRUCT)));
            Marshal.StructureToPtr(data, header, false);

            IntPtr result;
            if (SendMessageTimeout(window, WM_COPYDATA, IntPtr.Zero, header,
                    SMTO_ABORTIFHUNG, RequestTimeout, out result) == IntPtr.Zero)
            {
                // The UI thread did not answer, but may still read the request,
                // so the block is deliberately not freed.
                Debug.WriteLine("Visual D code search timed out");
                Marshal.FreeHGlobal(header);
                return false;
            }

            Marshal.FreeHGlobal(header);
            Marshal.FreeHGlobal(block);
            reply = result;
            return true;
        }

        static IntPtr GetWindow()
        {
            lock (Lock)
            {
                if (_window != IntPtr.Zero && IsWindow(_window))
                    return _window;

                _window = FindHelperWindow();
                return _window;
            }
        }

        // Message only windows are not limited to a single process, so make sure the
        // window belongs to this instance of Visual Studio.
        static IntPtr FindHelperWindow()
        {
            for (IntPtr hwnd = FindWindowEx(HWND_MESSAGE, IntPtr.Zero, WindowClassName, null);
                 hwnd != IntPtr.Zero;
                 hwnd = FindWindowEx(HWND_MESSAGE, hwnd, WindowClassName, null))
            {
                int processId;
                GetWindowThreadProcessId(hwnd, out processId);
                if (processId == ProcessId)
                    return hwnd;
            }
            return IntPtr.Zero;
        }

        // Builds the request as a single block of unmanaged memory, because WM_COPYDATA
        // transfers it as bytes. The strings follow the record as UTF-16 code units
        // without terminating zero.
        static IntPtr BuildRequest(uint kind, string pattern, string path, string scope,
            uint flags, int line, int maxResults, out int size)
        {
            pattern = pattern ?? string.Empty;
            path = path ?? string.Empty;
            scope = scope ?? string.Empty;

            SearchHelperRequest request = new SearchHelperRequest();
            request.kind = kind;
            request.flags = flags;
            request.line = line;
            request.maxResults = maxResults;
            request.patternLength = pattern.Length;
            request.pathLength = path.Length;
            request.scopeLength = scope.Length;

            size = Marshal.SizeOf(typeof(SearchHelperRequest))
                + (pattern.Length + path.Length + scope.Length) * 2;

            IntPtr block = Marshal.AllocHGlobal(size);
            Marshal.StructureToPtr(request, block, false);

            int offset = Marshal.SizeOf(typeof(SearchHelperRequest));
            offset = WriteString(block, offset, pattern);
            offset = WriteString(block, offset, path);
            WriteString(block, offset, scope);
            return block;
        }

        static int WriteString(IntPtr block, int offset, string text)
        {
            if (text.Length > 0)
                Marshal.Copy(text.ToCharArray(), 0, IntPtr.Add(block, offset), text.Length);
            return offset + text.Length * 2;
        }

        // The results are a BSTR allocated by visuald.dll.
        static string TakeBSTR(IntPtr address)
        {
            if (address == IntPtr.Zero)
                return null;

            string text = Marshal.PtrToStringBSTR(address);
            Marshal.FreeBSTR(address);
            return text;
        }

        [StructLayout(LayoutKind.Sequential)]
        struct COPYDATASTRUCT
        {
            public IntPtr dwData;
            public int cbData;
            public IntPtr lpData;
        }

        // The layout must match SearchHelperRequest in visuald\searchsymbol.d.
        [StructLayout(LayoutKind.Sequential)]
        struct SearchHelperRequest
        {
            public uint kind;          // RequestSearch or RequestOpen
            public uint flags;         // Flags*
            public int line;
            public int maxResults;
            public int patternLength;  // number of UTF-16 code units
            public int pathLength;
            public int scopeLength;
            public int reserved;
        }

        [DllImport("user32.dll", EntryPoint = "FindWindowExW", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern IntPtr FindWindowEx(IntPtr hWndParent, IntPtr hWndChildAfter, string className, string windowName);

        [DllImport("user32.dll", EntryPoint = "SendMessageTimeoutW", SetLastError = true)]
        static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam,
            uint flags, uint timeout, out IntPtr result);

        [DllImport("user32.dll", EntryPoint = "IsWindow")]
        [return: MarshalAs(UnmanagedType.Bool)]
        static extern bool IsWindow(IntPtr hWnd);

        [DllImport("user32.dll")]
        static extern uint GetWindowThreadProcessId(IntPtr hWnd, out int processId);
    }
}
