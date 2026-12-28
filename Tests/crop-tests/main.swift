import Foundation
import CoreGraphics
func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 0.0001 }
let wide = CGSize(width: 1920, height: 1080), tall = CGSize(width: 1000, height: 2000)
var crop = StrataCrop()
let whole = crop.rect(image: wide, ratio: 16 / 9)
precondition(near(whole.width, 1) && near(whole.height, 1))
for (image, ratio) in [(wide, 0.46), (wide, 1), (tall, 16 / 9), (tall, 0.68)] as [(CGSize, CGFloat)] {
    let part = StrataCrop().rect(image: image, ratio: ratio)
    precondition(near(part.width * image.width / (part.height * image.height), ratio), "the crop has the frame's shape")
    precondition(near(part.width, 1) || near(part.height, 1), "it uses as much as possible")
    precondition(near(part.midX, 0.5) && near(part.midY, 0.5))
}
crop.slide(by: CGSize(width: -5000, height: 5000), picture: CGSize(width: 320, height: 180), image: wide, ratio: 1)
precondition(near(crop.rect(image: wide, ratio: 1).minX, 0), "never leaves the picture")
crop.slide(by: CGSize(width: 32, height: 0), picture: CGSize(width: 320, height: 180), image: wide, ratio: 1)
precondition(near(crop.rect(image: wide, ratio: 1).minX, 0.1), "the frame follows the finger")
var pinched = StrataCrop()
let anchor = CGPoint(x: 0.25, y: 0.75), before = pinched.rect(image: wide, ratio: 1)
pinched.magnify(by: 2, at: anchor, image: wide, ratio: 1)
let after = pinched.rect(image: wide, ratio: 1)
precondition(near(before.minX + 0.25 * before.width, after.minX + 0.25 * after.width) && near(before.minY + 0.75 * before.height, after.minY + 0.75 * after.height))
pinched.magnify(by: 100, image: wide, ratio: 1); precondition(pinched.zoom == StrataCrop.closest)
pinched.magnify(by: 0.0001, image: wide, ratio: 1); precondition(pinched.zoom == 1)
let pixels = StrataCrop.pixels(CGRect(x: 0.9, y: 0.9, width: 0.2, height: 0.2), in: wide)
precondition(pixels.maxX <= 1920 && pixels.maxY <= 1080)
// One saved picture fills an iPhone exactly as chosen, and a TV around the same middle
for (image, zoom, x, y) in [(wide, 1.0, 0.5, 0.5), (wide, 1.6, 0.3, 0.6), (wide, 1.0, 0.5, 0.0), (CGSize(width: 3000, height: 1000), 1.0, 0.4, 0.5), (tall, 2.0, 0.9, 0.2)] as [(CGSize, CGFloat, CGFloat, CGFloat)] {
    let picked = StrataCrop(zoom: zoom, center: CGPoint(x: x, y: y)), phone: CGFloat = 2.17
    let own = picked.rect(image: image, ratio: phone), kept = picked.rect(image: image, ratio: phone, others: [16.0 / 10, 16.0 / 9, 21.0 / 9])
    precondition(kept.minX >= -0.0001 && kept.minY >= -0.0001 && kept.maxX <= 1.0001 && kept.maxY <= 1.0001, "inside the picture")
    let size = CGSize(width: kept.width * image.width, height: kept.height * image.height), shown = StrataCrop().rect(image: size, ratio: phone)
    precondition(near(shown.width * kept.width, own.width) && near(shown.height * kept.height, own.height) && near(kept.midX, own.midX) && near(kept.midY, own.midY), "the iPhone shows what was chosen")
    let tv = StrataCrop().rect(image: size, ratio: 16 / 9), best = picked.rect(image: image, ratio: 16 / 9)
    if near(y, 0.5), near(x, 0.5) { precondition(near(tv.height * kept.height, best.height) && near(tv.width * kept.width, best.width), "a TV gets its full height") }
}
let video = StrataCrop.videoSize(CGSize(width: 3841, height: 2161))
precondition(video.width == 1920 && video.height.truncatingRemainder(dividingBy: 2) == 0)
print("PASS: crops keep the frame's shape, stay inside the picture and zoom around the fingers.")
