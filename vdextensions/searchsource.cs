using Microsoft.VisualStudio.Search.Data;
using System;
using System.Collections.Generic;
using System.ComponentModel.Composition;
using System.Diagnostics;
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
    [Export(typeof(ISearchItemsSourceProvider))]
    [Microsoft.VisualStudio.Utilities.Name("Visual D Code Search")]
    [ProducesResultType(CodeSearchResultType.Class)]
    internal sealed class DSearchItemsSourceProvider
        : ISearchItemsSourceProvider
    {
        public ISearchItemsSource CreateItemsSource()
        {
            Debug.WriteLine("***** DSearchItemsSourceProvider.CreateItemsSource *****");
            return new DSearchItemsSource();
        }
    }

    internal sealed class DSearchItemsSource
        : SearchItemsSourceBase
    {
        public override Task PerformSearchAsync(
            ISearchQuery query,
            ISearchCallback callback,
            CancellationToken token)
        {
            string searchValue = query != null ? query.QueryString : null;
            Debug.WriteLine("Search PerformSearchAsync: " + searchValue);

            if (token.IsCancellationRequested || string.IsNullOrEmpty(searchValue))
                return Task.CompletedTask;

            // TODO: query Visual D's symbol database.
            callback.AddItem(new SearchResult(
                "d:TestItem",
                new TestItemViewFactory(),
                CodeSearchResultType.Class,
                "TestItem",
                "Visual D"));

            return Task.CompletedTask;
        }

        public override void InvokeResult(string resultId)
        {
            Debug.WriteLine("Search InvokeResult: " + resultId);

            // TODO: open the definition of the selected symbol.
        }

        public override Task<bool> IsResultApplicableAsync(
            string resultId,
            CancellationToken token)
        {
            return Task.FromResult(true);
        }
    }

    internal sealed class TestItemViewFactory
        : ISearchResultViewFactory
    {
        public SearchResultViewBase CreateSearchResultView(SearchResult searchResult)
        {
            return new TestItemView();
        }

        public Task<IReadOnlyList<SearchResultPreviewPanelBase>> GetPreviewPanelsAsync(
            SearchResult searchResult,
            SearchResultViewBase searchResultView)
        {
            return Task.FromResult<IReadOnlyList<SearchResultPreviewPanelBase>>(null);
        }
    }

    internal sealed class TestItemView
        : SearchResultViewBase
    {
        public TestItemView()
            : base("TestItem", "Visual D")
        {
        }

        public override void Invoke(CancellationToken cancellationToken)
        {
            Debug.WriteLine("TestItem selected");
        }
    }
}
