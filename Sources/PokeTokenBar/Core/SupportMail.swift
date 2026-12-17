import Foundation

/// 설정의 "문제점 알리기" — YP 저장소의 새 GitHub 이슈 페이지를 진단 정보가 채워진 상태로 연다.
/// 앱은 아무것도 전송하지 않는다 — 사용자가 브라우저에서 내용을 확인하고 직접 제출한다.
/// (포크 전에는 원작자 메일로 가는 mailto 였다. YP 리포트가 원작자에게 가지 않도록 이슈로 바꿨다.)
enum SupportMail {
    /// 새 이슈 페이지 — 유지보수자 개인 연락처를 앱에 넣지 않는다.
    static let newIssueURL = "\(AppBrand.repoURL)/issues/new"

    /// 이슈 URL 조립 — title/body 는 URLComponents 가 percent-encode (개행·한글 포함).
    static func issueURL(base: String = newIssueURL, title: String, body: String) -> URL? {
        guard var components = URLComponents(string: base) else { return nil }
        components.queryItems = [
            URLQueryItem(name: "title", value: title),
            URLQueryItem(name: "body", value: body),
        ]
        // URLComponents 는 query 의 '+' 를 percent-encode 하지 않아, GitHub 가 공백으로 디코드한다
        // (제목/본문의 'C++'·경로 등 왜곡). query 부분의 '+' 만 %2B 로 치환.
        guard let raw = components.url?.absoluteString else { return nil }
        guard let q = raw.firstIndex(of: "?") else { return URL(string: raw) }
        let head = raw[...q]
        let query = raw[raw.index(after: q)...].replacingOccurrences(of: "+", with: "%2B")
        return URL(string: head + query)
    }
}
