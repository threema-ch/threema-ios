import CoreServices
import XCTest

@testable import ThreemaFramework

final class ImageURLSenderItemCreatorTest: XCTestCase {
    
    let testBundle = Bundle(for: ImageURLSenderItemCreatorTest.self)
    
    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.
        AppGroup.setGroupID("group.ch.threema") // THREEMA_GROUP_IDENTIFIER @"group.ch.threema"
    }
    
    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }
    
    private static let jpg1 = "Bild-1-0"
    private static let heic1 = "Bild-2"
    private static let heic2 = "Bild-3"
    private static let pngRegular = "Bild-4"
    private static let pngSticker = "Bild-5-0"
    private static let pngAlpha = "Bild-5-1"
    private static let gifStatic = "Bild-6"
    private static let rawFilename = "Bild-7"
    private static let pngScreenshot = "Bild-8"
    
    let testMatrix: [(String, String, ImageSenderItemSize, CGFloat, String, NSNumber)] = [
        (heic1, "heic", .original, ImageSenderItemSize.original.resolution, UTType.jpeg.identifier, 1),
        (heic1, "heic", .extraLarge, ImageSenderItemSize.extraLarge.resolution, UTType.jpeg.identifier, 1),
        (heic1, "heic", .large, ImageSenderItemSize.large.resolution, UTType.jpeg.identifier, 1),
        (heic1, "heic", .medium, ImageSenderItemSize.medium.resolution, UTType.jpeg.identifier, 1),
        (heic1, "heic", .small, ImageSenderItemSize.small.resolution, UTType.jpeg.identifier, 1),
        (jpg1, "jpg", .original, ImageSenderItemSize.original.resolution, UTType.jpeg.identifier, 1),
        (jpg1, "jpg", .extraLarge, ImageSenderItemSize.extraLarge.resolution, UTType.jpeg.identifier, 1),
        (jpg1, "jpg", .large, ImageSenderItemSize.large.resolution, UTType.jpeg.identifier, 1),
        (jpg1, "jpg", .medium, ImageSenderItemSize.medium.resolution, UTType.jpeg.identifier, 1),
        (jpg1, "jpg", .small, ImageSenderItemSize.small.resolution, UTType.jpeg.identifier, 1),
        (gifStatic, "gif", .original, ImageSenderItemSize.original.resolution, UTType.gif.identifier, 1),
        (gifStatic, "gif", .extraLarge, ImageSenderItemSize.original.resolution, UTType.gif.identifier, 1),
        (gifStatic, "gif", .large, ImageSenderItemSize.original.resolution, UTType.gif.identifier, 1),
        (gifStatic, "gif", .medium, ImageSenderItemSize.original.resolution, UTType.gif.identifier, 1),
        (gifStatic, "gif", .small, ImageSenderItemSize.original.resolution, UTType.gif.identifier, 1),
        (pngRegular, "png", .original, ImageSenderItemSize.original.resolution, UTType.jpeg.identifier, 1),
        (pngRegular, "png", .extraLarge, ImageSenderItemSize.extraLarge.resolution, UTType.jpeg.identifier, 1),
        (pngRegular, "png", .large, ImageSenderItemSize.large.resolution, UTType.jpeg.identifier, 1),
        (pngRegular, "png", .medium, ImageSenderItemSize.medium.resolution, UTType.jpeg.identifier, 1),
        (pngRegular, "png", .small, ImageSenderItemSize.small.resolution, UTType.jpeg.identifier, 1),
        (pngSticker, "png", .original, ImageSenderItemSize.original.resolution, UTType.png.identifier, 2),
        (pngSticker, "png", .extraLarge, ImageSenderItemSize.extraLarge.resolution, UTType.png.identifier, 2),
        (pngSticker, "png", .large, ImageSenderItemSize.large.resolution, UTType.png.identifier, 2),
        (pngSticker, "png", .medium, ImageSenderItemSize.medium.resolution, UTType.png.identifier, 2),
        (pngSticker, "png", .small, ImageSenderItemSize.small.resolution, UTType.png.identifier, 2),
        (pngScreenshot, "png", .original, ImageSenderItemSize.original.resolution, UTType.jpeg.identifier, 1),
        (pngScreenshot, "png", .extraLarge, ImageSenderItemSize.extraLarge.resolution, UTType.jpeg.identifier, 1),
        (pngScreenshot, "png", .large, ImageSenderItemSize.large.resolution, UTType.jpeg.identifier, 1),
        (pngScreenshot, "png", .medium, ImageSenderItemSize.medium.resolution, UTType.jpeg.identifier, 1),
        (pngScreenshot, "png", .small, ImageSenderItemSize.small.resolution, UTType.jpeg.identifier, 1),
        (rawFilename, "dng", .original, ImageSenderItemSize.original.resolution, UTType.jpeg.identifier, 1),
        (rawFilename, "dng", .extraLarge, ImageSenderItemSize.extraLarge.resolution, UTType.jpeg.identifier, 1),
        (rawFilename, "dng", .large, ImageSenderItemSize.large.resolution, UTType.jpeg.identifier, 1),
        (rawFilename, "dng", .medium, ImageSenderItemSize.medium.resolution, UTType.jpeg.identifier, 1),
        (rawFilename, "dng", .small, ImageSenderItemSize.small.resolution, UTType.jpeg.identifier, 1),
    ]
    
    func testImageSize() throws {
        let matrix: [(String, String, ImageSenderItemSize, CGFloat)] = [
            ("Bild-1-1", "jpg", .original, 4592),
            (ImageURLSenderItemCreatorTest.jpg1, "jpg", .original, 1837),
            (ImageURLSenderItemCreatorTest.jpg1, "jpg", .small, ImageSenderItemSize.small.resolution),
            (ImageURLSenderItemCreatorTest.jpg1, "jpg", .medium, ImageSenderItemSize.medium.resolution),
            (ImageURLSenderItemCreatorTest.jpg1, "jpg", .large, ImageSenderItemSize.large.resolution),
            (ImageURLSenderItemCreatorTest.jpg1, "jpg", .extraLarge, ImageSenderItemSize.extraLarge.resolution),
            (ImageURLSenderItemCreatorTest.heic1, "heic", .small, ImageSenderItemSize.small.resolution),
            (ImageURLSenderItemCreatorTest.heic1, "heic", .medium, ImageSenderItemSize.medium.resolution),
            (ImageURLSenderItemCreatorTest.heic1, "heic", .large, ImageSenderItemSize.large.resolution),
            (ImageURLSenderItemCreatorTest.heic1, "heic", .extraLarge, ImageSenderItemSize.extraLarge.resolution),
        ]
        
        for item in matrix {
            let testImageURL = testBundle.url(forResource: item.0, withExtension: item.1)
            let testImageData = (try? Data(contentsOf: testImageURL!))!
            guard let image = UIImage(data: testImageData) else {
                XCTFail("Could not load image")
                return
            }
            
            let itemCreator = ImageURLSenderItemCreator(with: item.2, forceSize: true)
            
            let resolution = itemCreator.imageMaxSize(image)
            XCTAssert(resolution == item.3, "Expected \(item.3) but received \(resolution)")
        }
    }
    
    func testNumberOfImageSizes() {
        let noSizes = 5
        XCTAssert(
            ImageURLSenderItemCreator.imageSizes.count == noSizes,
            "Number of sizes should be \(noSizes). Check if settings still work."
        )
    }
    
    func testCreateSenderFromUIImage() {
        let matrix: [(filename: String, String, ImageSenderItemSize, CGFloat, expectedMimeType: String, NSNumber)] = [
            (
                ImageURLSenderItemCreatorTest.pngRegular,
                "png",
                .original,
                ImageSenderItemSize.original.resolution,
                UTType.jpeg.identifier,
                1
            ),
            (
                ImageURLSenderItemCreatorTest.pngRegular,
                "png",
                .extraLarge,
                ImageSenderItemSize.extraLarge.resolution,
                UTType.jpeg.identifier,
                1
            ),
            (
                ImageURLSenderItemCreatorTest.pngRegular,
                "png",
                .large,
                ImageSenderItemSize.large.resolution,
                UTType.jpeg.identifier,
                1
            ),
            (
                ImageURLSenderItemCreatorTest.pngRegular,
                "png",
                .medium,
                ImageSenderItemSize.medium.resolution,
                UTType.jpeg.identifier,
                1
            ),
            (
                ImageURLSenderItemCreatorTest.pngRegular,
                "png",
                .small,
                ImageSenderItemSize.small.resolution,
                UTType.jpeg.identifier,
                1
            ),
            (
                ImageURLSenderItemCreatorTest.pngSticker,
                "png",
                .original,
                ImageSenderItemSize.original.resolution,
                UTType.jpeg.identifier,
                2
            ),
            (
                ImageURLSenderItemCreatorTest.pngSticker,
                "png",
                .extraLarge,
                ImageSenderItemSize.extraLarge.resolution,
                UTType.jpeg.identifier,
                2
            ),
            (
                ImageURLSenderItemCreatorTest.pngSticker,
                "png",
                .large,
                ImageSenderItemSize.large.resolution,
                UTType.jpeg.identifier,
                2
            ),
            (
                ImageURLSenderItemCreatorTest.pngSticker,
                "png",
                .medium,
                ImageSenderItemSize.medium.resolution,
                UTType.jpeg.identifier,
                2
            ),
            (
                ImageURLSenderItemCreatorTest.pngSticker,
                "png",
                .small,
                ImageSenderItemSize.small.resolution,
                UTType.jpeg.identifier,
                2
            ),
        ]
        // swiftformat:enable all
        
        let specialTestMatrix = testMatrix[0..<10] + matrix
        
        for item in specialTestMatrix {
            let testImageURL = testBundle.url(forResource: item.0, withExtension: item.1)
            let testImageData = (try? Data(contentsOf: testImageURL!))!
            let itemCreator = ImageURLSenderItemCreator(with: item.2, forceSize: true)
            let senderItem = itemCreator.senderItem(from: testImageData, uti: UTType.jpeg.identifier)
            XCTAssert(senderItem!.caption == nil)
            XCTAssert(
                senderItem!.getMimeType() == UTIConverter.mimeType(fromUTI: item.4 as String),
                "\(item.0) had mime type \(senderItem!.getMimeType() ?? "") but expected \(item.4)"
            )
            XCTAssertNotNil(senderItem!.getThumbnail())
        }
    }

    func testCreateSenderFromData() {
        for item in testMatrix {
            let testImageURL = testBundle.url(forResource: item.0, withExtension: item.1)
            let testImageData = (try? Data(contentsOf: testImageURL!))!
            let itemCreator = ImageURLSenderItemCreator(with: item.2, forceSize: true)
            guard let senderItem = itemCreator.senderItem(from: testImageData, uti: item.4 as String) else {
                XCTFail("Could not create senderItem from valid testdata \(testImageURL!)")
                return
            }
            checkSenderItem(senderItem: senderItem, item: item)
        }
    }
    
    func testCreateSenderFromURL() {
        for item in testMatrix {
            let testImageURL = testBundle.url(forResource: item.0, withExtension: item.1)
            let itemCreator = ImageURLSenderItemCreator(with: item.2, forceSize: true)
            guard let senderItem = itemCreator.senderItem(from: testImageURL!) else {
                XCTFail("Could not create senderItem from valid testdata \(String(describing: testImageURL))")
                return
            }
            checkSenderItem(senderItem: senderItem, item: item)
        }
    }
    
    func checkSenderItem(
        senderItem: URLSenderItem,
        item: (String, String, ImageSenderItemSize, CGFloat, String, NSNumber)
    ) {
        let testImageURL = testBundle.url(forResource: item.0, withExtension: item.1)
        let testImageData = (try? Data(contentsOf: testImageURL!))!
        let image = UIImage(data: testImageData)!
        
        var height = item.3
        if height == 0.0 {
            height = image.size.height
        }
        var width = item.3
        if width == 0.0 {
            width = image.size.width
        }
        
        XCTAssert(senderItem.caption == nil)
        
        let goldUTI = UTIConverter.mimeType(fromUTI: item.4 as String)
        let actualUTI = senderItem.getMimeType()
        XCTAssert(
            actualUTI == goldUTI,
            "UTI must be \(String(describing: goldUTI)) but is \(String(describing: actualUTI))"
        )
        XCTAssert(
            senderItem.getHeight() <= height,
            "\(item.0): \(senderItem.getHeight()) should be less than or equal to \(height)"
        )
        XCTAssert(
            senderItem.getWidth() <= width,
            "\(item.0): \(senderItem.getWidth()) should be less than or equal to \(width)"
        )
        XCTAssertNotNil(senderItem.getThumbnail(), "Thumbnail must not be nil")
        XCTAssert(senderItem.renderType! == item.5)
    }
    
    func testAllowedUTITypes() {
        let matrix: [(String, Bool)] = [
            (UTType.png.identifier, true),
            (UTType.gif.identifier, true),
            (UTType.jpeg.identifier, true),
            (UTType.data.identifier, false),
            (UTType.bmp.identifier, false),
            (UTType.mp3.identifier, false),
        ]
        
        for item in matrix {
            XCTAssert(ImageURLSenderItemCreator().isAllowedUTI(uti: item.0 as String) == item.1)
        }
    }
    
    /// `testMatrix` covers a single raw extension: every UTI that is not allowed takes the same JPEG conversion path,
    /// so this only verifies that all raw extensions end up on that path
    func testRawImageExtensionsAreNotAllowedUTIs() throws {
        let rawExtensions = [
            "srf", "sr2", "raf", "pef", "orf", "nef", "mrw", "erf", "dng", "dcr", "crw", "cr2", "arw", "raw",
        ]
        let creator = ImageURLSenderItemCreator()

        for rawExtension in rawExtensions {
            let testImageURL = try XCTUnwrap(
                testBundle.url(forResource: ImageURLSenderItemCreatorTest.rawFilename, withExtension: rawExtension)
            )
            let uti = try XCTUnwrap(UTIConverter.uti(forFileURL: testImageURL))
            XCTAssertFalse(creator.isAllowedUTI(uti: uti), "\(rawExtension) with UTI \(uti) must be converted to JPEG")
        }
    }

    func testHasAlpha() {
        let creator = ImageURLSenderItemCreator()
        let testHasAlphaMatrix: [(String, String, ImageSenderItemSize, Bool, Bool)] = [
            (ImageURLSenderItemCreatorTest.pngRegular, "png", .original, false, false),
            (ImageURLSenderItemCreatorTest.pngSticker, "png", .original, true, true),
            (ImageURLSenderItemCreatorTest.pngScreenshot, "png", .original, false, false),
            (ImageURLSenderItemCreatorTest.pngAlpha, "png", .original, true, false),
        ]
        
        for item in testHasAlphaMatrix {
            let testImageURL = testBundle.url(forResource: item.0, withExtension: item.1)
            let testImageData = (try? Data(contentsOf: testImageURL!))!
            let image = UIImage(data: testImageData)!
            let hasAlpha = creator.hasAlpha(image: image.cgImage!)
            let hasTransparentPixel = creator.hasTransparentPixel(cgImage: image.cgImage!)
            XCTAssert(hasAlpha == item.3, "\(item.0) should be \(item.3) but is \(hasAlpha)")
            XCTAssert(hasTransparentPixel == item.4, "\(item.0) Should be \(item.4) but is \(hasTransparentPixel)")
        }
    }
    
    func testGarbageData() {
        let data = Data(count: 128)
        let creator = ImageURLSenderItemCreator()
        let item = creator.senderItem(from: data, uti: UTType.gif.identifier)
        XCTAssert(item == nil)
    }
    
    func testGarbageURL() {
        let urlMatrix: [String] = [
            "https://threema.ch/en",
            "file://threema.ch/en",
        ]
        
        for urlString in urlMatrix {
            guard let url = URL(string: urlString) else {
                XCTFail("Invalid test parameter \(urlString)")
                return
            }
            let creator = ImageURLSenderItemCreator()
            let item = creator.senderItem(from: url)
            XCTAssert(item == nil)
        }
    }
}
