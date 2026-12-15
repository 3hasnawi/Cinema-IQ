
// Compiled with the Mac copy of CloudClient to reuse its authenticated transport.
extension CloudClient {
    public func latestChange(_ session:CloudSession, profile:String) async throws -> Date {
        guard var url=URLComponents(string:"\(documentsURL)/users/\(session.uid)/profiles/\(profile)/entries") else {
            throw CloudError.invalidResponse
        }
        url.queryItems=[
            URLQueryItem(name:"pageSize",value:"1"),
            URLQueryItem(name:"orderBy",value:"updatedAt desc"),
            URLQueryItem(name:"mask.fieldPaths",value:"updatedAt")
        ]
        guard let endpoint=url.url,
              let response=try await send(endpoint,method:"GET",body:nil,token:session.idToken) as? [String:Any] else {
            throw CloudError.invalidResponse
        }
        guard let doc=(response["documents"] as? [[String:Any]])?.first else{return .distantPast}
        guard let fields=doc["fields"] as? [String:Any],let date=Self.date(fields["updatedAt"]) else {
            throw CloudError.invalidResponse
        }
        return date
    }
}
