import Foundation
import CryptoKit

// Verify both signatures with the public key embedded in the distribution build.
let args = CommandLine.arguments
guard args.count == 4 else { fatalError("Expected plist, signed appcast and DMG") }
let config = try PropertyListSerialization.propertyList(from: Data(contentsOf: URL(fileURLWithPath: args[1])), format:nil) as! [String:Any]
let key = try Curve25519.Signing.PublicKey(rawRepresentation:Data(base64Encoded:config["SUPublicEDKey"] as! String)!)
let feed = try Data(contentsOf:URL(fileURLWithPath:args[2]))
let marker = Data("<!-- sparkle-signatures:".utf8)
guard let start = feed.range(of:marker,options:.backwards)?.lowerBound else {fatalError("Missing feed signature")}
let trailer = String(decoding:feed[start...],as:UTF8.self)
func field(_ name:String)->String {
    String(trailer.split(separator:"\n").first{$0.hasPrefix(name + ": ")}!.dropFirst(name.count+2))
}
guard Int(field("length")) == start,let signature=Data(base64Encoded:field("edSignature")),
      key.isValidSignature(signature,for:feed.prefix(start)) else {fatalError("Incorrect feed signature")}
let document=try XMLDocument(data:feed,options:[.nodeLoadExternalEntitiesNever])
let channel=document.rootElement()!.elements(forName:"channel").first!
let item=channel.elements(forName:"item").first!
let asset=item.elements(forName:"enclosure").first!
let archive=URL(fileURLWithPath:args[3])
let data=try Data(contentsOf:archive)
let version=config["CFBundleShortVersionString"] as! String
let address="https://github.com/3hasnawi/Cinema-IQ/releases/download/macos-\(version)/\(archive.lastPathComponent)"
guard channel.elements(forName:"sparkle:bundleIdentifier").first?.stringValue == config["CFBundleIdentifier"] as? String,
      item.elements(forName:"sparkle:version").first?.stringValue == config["CFBundleVersion"] as? String,
      item.elements(forName:"sparkle:shortVersionString").first?.stringValue == version,
      asset.attribute(forName:"url")?.stringValue == address,
      asset.attribute(forName:"length")?.stringValue == String(data.count),
      let sig=Data(base64Encoded:asset.attribute(forName:"sparkle:edSignature")?.stringValue ?? ""),
      key.isValidSignature(sig,for:data) else {fatalError("Invalid update or metadata")}
print("Verified feed, version, URL and DMG signature")
