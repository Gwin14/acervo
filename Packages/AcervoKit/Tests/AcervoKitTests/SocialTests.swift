import Foundation
import Testing
@testable import AcervoKit

@Suite("Posts")
struct SocialTests {
    @Test(arguments: [
        ("https://x.com/i/status/1349129669258448897", SocialNetwork.x, "platform.twitter.com/embed/Tweet.html?id=1349129669258448897"),
        ("https://twitter.com/jack/status/20?s=46", .x, "id=20"),
        ("https://www.instagram.com/reel/CUbHfhpswxt/?igsh=abc", .instagram, "/p/CUbHfhpswxt/embed/captioned"),
        ("https://www.instagram.com/everydayastronaut/p/CUbHfhpswxt/", .instagram, "/p/CUbHfhpswxt/embed"),
        ("https://www.threads.net/@zuck/post/CuVwXhfRHd9", .threads, "threads.com/@zuck/post/CuVwXhfRHd9/embed"),
        ("https://www.facebook.com/zuck/posts/10102577175875681", .facebook, "plugins/post.php?href="),
        ("https://www.facebook.com/reel/123456789", .facebook, "plugins/video.php"),
        ("https://www.linkedin.com/posts/satyanadella_x-activity-7434963514328387584-DFfv", .linkedin, "urn:li:activity:7434963514328387584"),
        ("https://www.linkedin.com/feed/update/urn:li:share:7434963514328387584/", .linkedin, "urn:li:share:7434963514328387584"),
        ("https://www.tiktok.com/@natgeo/video/7631247394838957326?lang=en", .tiktok, "tiktok.com/@natgeo/video/7631247394838957326"),
        ("https://www.reddit.com/r/pics/comments/haucpf/a/?rdt=1", .reddit, "embed.reddit.com/r/pics/comments/haucpf"),
    ])
    func finds(_ address: String, _ network: SocialNetwork, _ part: String) throws {
        let post = try #require(SocialNetwork.post(at: URL(string: address)!))
        #expect(post.network == network)
        #expect(post.embed.absoluteString.contains(part), "\(post.embed)")
    }

    @Test(arguments: ["https://x.com/jack", "https://www.instagram.com/everydayastronaut/", "https://www.facebook.com/zuck", "https://www.linkedin.com/in/satyanadella", "https://www.reddit.com/r/pics/", "https://www.tiktok.com/@natgeo", "https://example.com/p/abc"])
    func leavesProfilesAlone(_ address: String) { #expect(SocialNetwork.post(at: URL(string: address)!) == nil) }

    @Test func datesComeFromTheIds() throws {
        func day(_ a: String) throws -> String { try #require(SocialNetwork.post(at: URL(string: a)!)?.date).formatted(.iso8601.year().month().day()) }
        #expect(try day("https://www.instagram.com/p/CUbHfhpswxt/") == "2021-09-29")
        #expect(try day("https://x.com/a/status/1349129669258448897") == "2021-01-12")
        #expect(try day("https://www.linkedin.com/posts/x_activity-7434963514328387584-DFfv") == "2026-03-04")
        #expect(try day("https://www.tiktok.com/@natgeo/video/7631247394838957326") == "2026-04-21")
    }

    @Test func shortLinks() {
        #expect(SocialNetwork.isShortLink(URL(string: "https://vm.tiktok.com/ZM123/")!))
        #expect(SocialNetwork.isShortLink(URL(string: "https://www.reddit.com/r/pics/s/AbC123")!))
        #expect(SocialNetwork.isShortLink(URL(string: "https://www.facebook.com/share/p/abc/")!))
        #expect(!SocialNetwork.isShortLink(URL(string: "https://www.reddit.com/r/pics/comments/haucpf/a/")!))
    }

    @Test func aFaceKeptInTheItemReadsBack() async {
        let data = Data((0..<400).map { UInt8($0 % 256) })
        #expect(await MetadataService.shared.image(at: URL(string: "data:image/jpeg;base64," + data.base64EncodedString())!) == data)
    }
}
