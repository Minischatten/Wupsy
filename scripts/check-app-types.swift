// Checks that every type the given Info.plist exports is known to Launch Services,
// with its conformances and filename extensions. Used by register-test-app.sh.
import Foundation
import UniformTypeIdentifiers

let arguments = CommandLine.arguments
guard arguments.count == 2,
    let plist = NSDictionary(contentsOfFile: arguments[1]),
    let declarations = plist["UTExportedTypeDeclarations"] as? [[String: Any]],
    !declarations.isEmpty
else {
    let usage = "Usage: check-app-types.swift <Info.plist with exported types>\n"
    FileHandle.standardError.write(Data(usage.utf8))
    exit(2)
}
var failures = 0
for declaration in declarations {
    let identifier = declaration["UTTypeIdentifier"] as? String ?? "?"
    guard let type = UTType(identifier), type.isDeclared else {
        print("Not declared: \(identifier)")
        failures += 1
        continue
    }
    for parent in declaration["UTTypeConformsTo"] as? [String] ?? [] {
        if let parentType = UTType(parent), !type.conforms(to: parentType) {
            print("\(identifier) does not conform to \(parent)")
            failures += 1
        }
    }
    let tags = declaration["UTTypeTagSpecification"] as? [String: Any]
    for ext in tags?["public.filename-extension"] as? [String] ?? [] {
        let resolved = UTType(filenameExtension: ext)?.identifier ?? "none"
        if resolved != identifier {
            print("Extension .\(ext) resolves to \(resolved), expected \(identifier)")
            failures += 1
        }
    }
    print("Declared: \(identifier)")
}
exit(failures == 0 ? 0 : 1)
