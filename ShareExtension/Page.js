var Page = function () {};
Page.prototype = {
  run: function (args) {
    // The page as the person sees it, so private and logged in pages work too.
    var html = document.documentElement.outerHTML;
    args.completionFunction({
      url: document.URL,
      title: document.title,
      selection: String(window.getSelection() || ""),
      html: html.length < 3000000 ? html : ""
    });
  }
};
var ExtensionPreprocessingJS = new Page();
