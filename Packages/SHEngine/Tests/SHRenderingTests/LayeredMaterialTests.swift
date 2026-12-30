import AtomicBase
import CoreImage
import Foundation
import SHRendering
import Testing

@Test func rejectsInvalidLayerSettingsBeforeLoadingImages() throws {
    for (sheet, meters) in [("../test.png", 1), ("detail.png", 0), ("detail.png", -1)] {
        let json = """
            {"sheet":"\(sheet)", "projection":"xy", "detailMeters":\(meters), "strength":1, "midpoint":110}
            """
        #expect(throws: LayeredMaterial.LoadError.invalidDefinition) {
            try LayeredMaterial(json: Data(json.utf8), directory: FileManager.default.temporaryDirectory)
        }
    }
}

@Test @MainActor func bindingDetailClearsOldWearAndPreservesHostParameters() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let scan = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 64, height: 64))
    try CIContext().writePNGRepresentation(
        of: scan, to: directory.appending(path: "detail.png"), format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB()
    )
    let json = """
        {"sheet":"detail.png", "projection":"yz", "detailMeters":3, "strength":0.8, "midpoint":102}
        """
    let detail = try LayeredMaterial(json: Data(json.utf8), directory: directory)
    let base = TextureReference.generated(TextureAsset(width: 1, height: 1, bytes: [0, 0, 0, 255]))
    let material = ShaderMaterial(shaderID: "test", textures: [base, base, base])
    let previous = SIMD4<Float>(1, 2, 3, 4)
    material.parameters.vector0 = previous
    material.parameters.vector6 = previous
    material.parameters.vector9 = previous
    detail.bind(to: material)
    #expect(material.textures == [base, base])
    #expect(material.parameters.vector4 == [0, 2, 3, 0.4])
    #expect(material.parameters.vector5 == [0.8, 0.8, 0, 0])
    #expect(material.parameters.vector6 == .zero)
    detail.show(.upscaled, on: material)
    #expect(material.parameters.vector4.x == 1)
    #expect(material.textures.count == 2 && material.textures[0] == base && material.textures[1] != base)
    #expect(material.parameters.vector0 == previous)
    #expect(material.parameters.vector9 == previous)
}

@Test @MainActor func physicalMaterialRequiresCompleteMatchingMaps() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let context = CIContext()
    func write(_ name: String, size: Int = 64) throws {
        let map = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: size, height: size))
        try context.writePNGRepresentation(
            of: map, to: directory.appending(path: name + ".png"), format: .RGBA8,
            colorSpace: CGColorSpaceCreateDeviceRGB())
    }
    let json = """
        {"sheet":"floor.png", "projection":"xz", "detailMeters":2, "midpoint":110, "strength":1,
         "pbr":{"meters":4, "grainMillimeters":4, "crackMillimeters":12}}
        """
    for name in ["floor", "floor-Height", "floor-Color", "floor-Normal"] { try write(name) }
    let surface = try LayeredMaterial(json: Data(json.utf8), directory: directory)
    let tint = TextureReference.generated(TextureAsset(width: 1, height: 1, bytes: [80, 60, 55, 255]))
    #expect(surface.physicalMaterial(tint: tint, cullMode: .back) == nil)
    try write("floor-ORM", size: 128)
    #expect(try !LayeredMaterial(json: Data(json.utf8), directory: directory).hasMaps)
    try write("floor-ORM")
    let complete = try LayeredMaterial(json: Data(json.utf8), directory: directory)
    let physical = try #require(complete.physicalMaterial(tint: tint, cullMode: .back))
    #expect(physical.textureMapping == .worldTriplanar)
    #expect(physical.uvTransform.scale.x == 0.25)
    #expect(physical.textureFactors.displacementScale == 0.016)
    #expect(physical.lightmapTexture == tint)
    #expect(physical.lightingEnabled)
    #expect(physical.normalTexture == .file(directory.appending(path: "floor-Normal.png"), colorEncoding: .linear))
    #expect(
        physical.displacementTexture == .file(directory.appending(path: "floor-Height.png"), colorEncoding: .linear))
    #expect(physical.occlusionRoughnessMetallicTexture != nil)
}
