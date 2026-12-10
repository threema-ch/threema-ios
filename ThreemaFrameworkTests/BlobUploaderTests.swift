import PromiseKit
import Testing
import ThreemaEssentials

@testable import ThreemaFramework

struct BlobUploaderTests {
    
    private let testingError = NSError(domain: "BlobUploaderTests", code: 0)
    
    // MARK: - Basic
    
    @Test func `Basic async upload`() async throws {
        let blobID = BytesUtility.generateBlobID()
        let url = uniqueTestURL()
        let token = "TestToken"
        
        let (blobUploader, testBlobData, managedObjectID, blobURLMock) = makeBlobUploader(
            blobID: .success(blobID),
            url: url,
            token: token
        )
        
        let actualBlobID = try await blobUploader.upload(
            blobData: testBlobData,
            origin: .local,
            setPersistParam: true,
            objectID: managedObjectID
        )
        
        let request = try #require(URLProtocolMock.requests[url])
        
        try await validateBasicUpload(
            blobID: blobID,
            url: url,
            token: token,
            actualBlobID: actualBlobID,
            request: request,
            blobURLMock: blobURLMock,
        )
    }
    
    @Test func `Basic promise upload`() async throws {
        let blobID = BytesUtility.generateBlobID()
        let url = uniqueTestURL()
        let token = "TestToken"
        
        let (blobUploader, testBlobData, _, blobURLMock) = makeBlobUploader(
            blobID: .success(blobID),
            url: url,
            token: token
        )
        
        let promise = blobUploader.upload(
            data: testBlobData,
            origin: .local,
            setPersistParam: true
        )
        
        let actualBlobID: Data = try await promise.async()
                
        let request = try #require(URLProtocolMock.requests[url])
     
        try await validateBasicUpload(
            blobID: blobID,
            url: url,
            token: token,
            actualBlobID: actualBlobID,
            request: request,
            blobURLMock: blobURLMock,
        )
    }
    
    private func validateBasicUpload(
        blobID: Data,
        url: URL,
        token: String,
        actualBlobID: Data,
        request: URLRequest,
        blobURLMock: BlobURLMock,
    ) async throws {
        #expect(actualBlobID == blobID)

        #expect(request.url == url)
        #expect(request.httpMethod == "POST")
        #expect(
            request.value(forHTTPHeaderField: "Authorization") == token,
            "Each upload should have an authorization token"
        )
        
        #expect(blobURLMock.resetCachesCalls == 0, "In a normal flow no explicit cache reset should happen")
    }
    
    // MARK: - Upload error
    
    @Test func `Upload error with async`() async throws {
        let url = uniqueTestURL()
        
        let (blobUploader, testBlobData, managedObjectID, blobURLMock) = makeBlobUploader(
            blobID: .failure(testingError),
            url: url
        )
        
        // Because the error is enriched with some URLSessionTask information we can't directly match it
        let actualError = try await #require(throws: (any Error).self) {
            try await blobUploader.upload(
                blobData: testBlobData,
                origin: .local,
                setPersistParam: true,
                objectID: managedObjectID
            )
        }
        
        validateUploadError(actualError, blobURLMock: blobURLMock)
    }
    
    @Test func `Upload error with promise`() async throws {
        let url = uniqueTestURL()
        
        let (blobUploader, testBlobData, _, blobURLMock) = makeBlobUploader(blobID: .failure(testingError), url: url)
        
        let promise: Promise<Data> = blobUploader.upload(
            data: testBlobData,
            origin: .local,
            setPersistParam: true
        )
        
        // Because the error is enriched with some URLSessionTask information we can't directly match it
        let actualError = try await #require(throws: (any Error).self) {
            try await promise.async()
        }
        
        validateUploadError(actualError, blobURLMock: blobURLMock)
    }
    
    private func validateUploadError(_ error: Error, blobURLMock: BlobURLMock) {
        let nsError = error as NSError
        
        #expect(nsError.domain == testingError.domain)
        #expect(nsError.code == testingError.code)
        
        #expect(blobURLMock.resetCachesCalls == 1, "On an upload error the caches should be reset")
    }
    
    // MARK: - Invalid blob ID
    
    @Test func `Invalid blob ID with async`() async throws {
        let url = uniqueTestURL()
        let token = "TestToken"
        let invalidResponseData = Data("ij".utf8)
        
        let (blobUploader, testBlobData, managedObjectID, blobURLMock) = makeBlobUploader(
            blobID: .success(Data()),
            url: url,
            token: token,
            rawResponseData: invalidResponseData
        )
        
        await #expect(throws: BlobUploader.BlobUploaderError.idGenerationFailed) {
            try await blobUploader.upload(
                blobData: testBlobData,
                origin: .local,
                setPersistParam: true,
                objectID: managedObjectID
            )
        }
        
        #expect(blobURLMock.resetCachesCalls == 0, "As only the response if invalid we don't need a cache reset")
    }
    
    @Test func `Invalid blob ID with promise`() async throws {
        let url = uniqueTestURL()
        let token = "TestToken"
        let invalidResponseData = Data("ij".utf8)
        
        let (blobUploader, testBlobData, _, blobURLMock) = makeBlobUploader(
            blobID: .success(Data()),
            url: url,
            token: token,
            rawResponseData: invalidResponseData
        )
        
        let promise = blobUploader.upload(
            data: testBlobData,
            origin: .local,
            setPersistParam: true
        )
        
        await #expect(throws: BlobUploader.BlobUploaderError.idGenerationFailed) {
            try await promise.async()
        }
        
        #expect(blobURLMock.resetCachesCalls == 0, "As only the response if invalid we don't need a cache reset")
    }
    
    // MARK: - Helper
    
    private func makeBlobUploader(
        blobID: Swift.Result<Data, any Error> = .success(BytesUtility.generateBlobID()),
        url: URL,
        token: String = "TestToken",
        rawResponseData: Data? = nil,
    ) -> (BlobUploader, Data, NSManagedObjectID, BlobURLMock) {
        
        switch blobID {
        
        case let .success(blobID):
            
            // The blob ID is transferred as hex string encoded with ASCII if we don't explicitly override it
            let responseData = rawResponseData ?? BytesUtility.toHexString(data: blobID).data(using: .ascii)!
            
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
            
            URLProtocolMock.mockResponses[url] = (
                (nil, responseData, response, nil),
                nil
            )
            
        case let .failure(error):
            URLProtocolMock.mockResponses[url] = (
                (error, nil, nil, nil),
                nil
            )
        }
        
        let blobURLMock = BlobURLMock(url: .success(url), token: token)
        
        let blobUploader = BlobUploader(
            blobURL: blobURLMock,
            sessionManager: URLSessionManager(with: TestSessionProvider())
        )
        
        let testBlobData = Data("This is test blob data".utf8)
        let fileDataEntity = TestDatabase().preparer.createFileDataEntity(data: testBlobData)
        
        return (blobUploader, testBlobData, fileDataEntity.objectID, blobURLMock)
    }
    
    private func uniqueTestURL() -> URL {
        let uuid = UUID().uuidString
        let baseURL = URL(string: "https://example.com")!
        
        return baseURL.appending(path: uuid)
    }
}
