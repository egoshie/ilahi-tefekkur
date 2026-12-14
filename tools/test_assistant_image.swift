// Run on the macOS compile runner with the exact production AssistantImage
// definition from AppDelegate. No user photos or Gemini requests are used.
import Foundation
import CoreGraphics
import ImageIO

func imageFixture(_ type: String, width: Int, height: Int, orientation: Int) -> Data {
    let ctx = CGContext(data: nil, width: width, height: height,
                        bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.setFillColor(gray: 0.35, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let encoded = NSMutableData()
    let dest = CGImageDestinationCreateWithData(encoded, type as CFString, 1, nil)!
    let properties: [CFString: Any] = [
        kCGImagePropertyOrientation: orientation,
        kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 1.0, kCGImagePropertyGPSLatitudeRef: "N"]
    ]
    CGImageDestinationAddImage(dest, ctx.makeImage()!, properties as CFDictionary)
    precondition(CGImageDestinationFinalize(dest))
    return encoded as Data
}

func verify(_ input: Data, width: Int, height: Int) {
    guard let jpeg = AssistantImage.prepare(input),
          let src = CGImageSourceCreateWithData(jpeg as CFData, nil),
          let type = CGImageSourceGetType(src),
          let info = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else {
        fatalError("Cannot read re-encoded image")
    }
    precondition(type as String == "public.jpeg")
    precondition(info[kCGImagePropertyPixelWidth] as? Int == width)
    precondition(info[kCGImagePropertyPixelHeight] as? Int == height)
    precondition(info[kCGImagePropertyGPSDictionary] == nil)
    precondition((info[kCGImagePropertyOrientation] as? Int ?? 1) == 1)
}

verify(imageFixture("public.jpeg", width: 160, height: 80, orientation: 6), width: 80, height: 160)
verify(imageFixture("public.png", width: 3200, height: 1600, orientation: 1), width: 2560, height: 1280)
precondition(AssistantImage.prepare(Data()) == nil)
precondition(AssistantImage.prepare(Data("invalid".utf8)) == nil)
precondition(AssistantImage.prepare(Data(count: 15 * 1024 * 1024 + 1)) == nil)
print("Assistant images passed JPEG orientation, PNG resizing, metadata removal and invalid input checks.")
