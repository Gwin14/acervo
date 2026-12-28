import Foundation
import WebKit

/// Some pages only exist after their scripts run. This loads them in an
/// invisible WebKit page and hands back the final HTML.
@MainActor
public enum RenderedPageLoader {
    public static func html(for url: URL, timeout: Duration = .seconds(14)) async -> (html: String, url: URL)? {
        var config = WebPage.Configuration()
        config.websiteDataStore = .nonPersistent()
        let page = WebPage(configuration: config)
        page.customUserAgent = HTTPClient.userAgent

        let load = Task { @MainActor in
            for try await event in page.load(URLRequest(url: url)) where event == .finished { break }
        }
        let watchdog = Task { @MainActor in
            try await Task.sleep(for: timeout)
            load.cancel()
            page.stopLoading()
        }
        _ = try? await load.value
        watchdog.cancel()
        // Give client side rendering a moment to fill the head tags.
        try? await Task.sleep(for: .milliseconds(700))
        guard let html = try? await page.callJavaScript("return document.documentElement.outerHTML") as? String, html.count > 400 else { return nil }
        return (html, page.url ?? url)
    }
}
