import SceneKit
import UIKit
import MotorCore

/// Isi file `Resources/Models/<nama>.json` (dibuat oleh tools/model/build.mjs).
struct ModelManifest: Decodable {
    struct Part: Decodable {
        var name: String
        var material: String
        var tag: String?
        var vertexOffset: Int
        var vertexCount: Int
        var indexOffset: Int
        var indexCount: Int
        /// Komponen dalam (mesin, aki, dll.): hanya tampil di mode X-ray.
        var `internal`: Bool?
        /// Nama kelompok cover (mis. "cvt"): bagian ini bergeser terbuka saat isinya dipilih.
        var cover: String?
    }
    struct Bounds: Decodable { var min: [Float]; var max: [Float] }

    var format: Int
    var vertexStride: Int
    var vertexCount: Int
    var indexByteOffset: Int
    var indexCount: Int
    var bounds: Bounds
    var materials: [String]
    var tags: [String]
    var parts: [Part]
}

struct MaterialLibrary: Decodable {
    struct Def: Decodable {
        var color: String
        var metalness: Double
        var roughness: Double
        var clearcoat: Double?
        var opacity: Double?
        var emission: String?
        var emissionStrength: Double?
    }
    var materials: [String: Def]
}

/// Model yang sudah dimuat: node akar + peta tag → node.
final class LoadedMotorModel {
    let root: SCNNode
    let partNodes: [SCNNode]
    let tagByNodeName: [String: String]
    let internalNodeNames: Set<String>
    /// Node cover per kelompok (mis. "cvt" → cover CVT).
    let coverNodes: [String: [SCNNode]]
    /// Isi di balik cover per kelompok (nama bagian berawalan "<kelompok>_in_").
    let coverContents: [String: Set<String>]
    /// Material asli per bagian (untuk dikembalikan setelah mode X-ray).
    let originalMaterials: [String: SCNMaterial]
    let materialsByName: [String: SCNMaterial]
    let bounds: (min: SCNVector3, max: SCNVector3)

    init(root: SCNNode, partNodes: [SCNNode], tagByNodeName: [String: String], internalNodeNames: Set<String>,
         coverNodes: [String: [SCNNode]], coverContents: [String: Set<String>],
         originalMaterials: [String: SCNMaterial], materialsByName: [String: SCNMaterial],
         bounds: (min: SCNVector3, max: SCNVector3)) {
        self.root = root
        self.partNodes = partNodes
        self.tagByNodeName = tagByNodeName
        self.internalNodeNames = internalNodeNames
        self.coverNodes = coverNodes
        self.coverContents = coverContents
        self.originalMaterials = originalMaterials
        self.materialsByName = materialsByName
        self.bounds = bounds
    }

    func nodes(withTags tags: Set<String>) -> [SCNNode] {
        partNodes.filter { node in
            guard let name = node.name, let tag = tagByNodeName[name] else { return false }
            return tags.contains(tag)
        }
    }
}

enum MotorModelLoader {
    enum LoadError: Error { case missingResource(String), badData }

    /// Cache per nama model, karena file biner cukup besar dan dipakai ulang.
    @MainActor private static var cache: [String: (ModelManifest, Data, MaterialLibrary)] = [:]

    @MainActor
    static func load(_ resource: String, bodyHex: String) throws -> LoadedMotorModel {
        let (manifest, bin, library) = try rawData(resource)

        var materials: [String: SCNMaterial] = [:]
        for name in manifest.materials {
            let def = library.materials[name] ?? MaterialLibrary.Def(color: "#888888", metalness: 0.2, roughness: 0.6)
            materials[name] = makeMaterial(def, name: name)
        }
        applyBodyColor(bodyHex, to: materials["body"])

        let root = SCNNode()
        root.name = "motor"
        var nodes: [SCNNode] = []
        var tags: [String: String] = [:]
        var originals: [String: SCNMaterial] = [:]
        var internals = Set<String>()
        var covers: [String: [SCNNode]] = [:]
        let stride = manifest.vertexStride * MemoryLayout<Float>.size

        for part in manifest.parts {
            let vStart = part.vertexOffset * stride
            let vData = bin.subdata(in: vStart ..< vStart + part.vertexCount * stride)
            let positions = SCNGeometrySource(data: vData, semantic: .vertex, vectorCount: part.vertexCount,
                                              usesFloatComponents: true, componentsPerVector: 3,
                                              bytesPerComponent: MemoryLayout<Float>.size, dataOffset: 0, dataStride: stride)
            let normals = SCNGeometrySource(data: vData, semantic: .normal, vectorCount: part.vertexCount,
                                            usesFloatComponents: true, componentsPerVector: 3,
                                            bytesPerComponent: MemoryLayout<Float>.size,
                                            dataOffset: 3 * MemoryLayout<Float>.size, dataStride: stride)
            let iStart = manifest.indexByteOffset + part.indexOffset * MemoryLayout<UInt32>.size
            let iData = bin.subdata(in: iStart ..< iStart + part.indexCount * MemoryLayout<UInt32>.size)
            let element = SCNGeometryElement(data: iData, primitiveType: .triangles,
                                             primitiveCount: part.indexCount / 3,
                                             bytesPerIndex: MemoryLayout<UInt32>.size)
            let geometry = SCNGeometry(sources: [positions, normals], elements: [element])
            let material = materials[part.material] ?? SCNMaterial()
            geometry.materials = [material]
            let node = SCNNode(geometry: geometry)
            node.name = part.name
            node.castsShadow = true
            if let tag = part.tag { tags[part.name] = tag }
            if part.internal == true {
                internals.insert(part.name)
                node.isHidden = true
            }
            if let group = part.cover { covers[group, default: []].append(node) }
            originals[part.name] = material
            root.addChildNode(node)
            nodes.append(node)
        }

        let b = manifest.bounds
        let bounds = (SCNVector3(b.min[0], b.min[1], b.min[2]), SCNVector3(b.max[0], b.max[1], b.max[2]))
        var contents: [String: Set<String>] = [:]
        for group in covers.keys {
            contents[group] = Set(manifest.parts.map(\.name).filter { $0.hasPrefix("\(group)_in_") })
        }
        return LoadedMotorModel(root: root, partNodes: nodes, tagByNodeName: tags, internalNodeNames: internals,
                                coverNodes: covers, coverContents: contents,
                                originalMaterials: originals, materialsByName: materials, bounds: bounds)
    }

    @MainActor
    private static func rawData(_ resource: String) throws -> (ModelManifest, Data, MaterialLibrary) {
        if let hit = cache[resource] { return hit }
        guard let manifestURL = Bundle.main.url(forResource: resource, withExtension: "json"),
              let binURL = Bundle.main.url(forResource: resource, withExtension: "bin") else {
            throw LoadError.missingResource(resource)
        }
        guard let libURL = Bundle.main.url(forResource: "materials", withExtension: "json") else {
            throw LoadError.missingResource("materials")
        }
        let manifest = try JSONDecoder().decode(ModelManifest.self, from: Data(contentsOf: manifestURL))
        let bin = try Data(contentsOf: binURL, options: .mappedIfSafe)
        let library = try JSONDecoder().decode(MaterialLibrary.self, from: Data(contentsOf: libURL))
        guard bin.count >= manifest.indexByteOffset + manifest.indexCount * 4 else { throw LoadError.badData }
        let entry = (manifest, bin, library)
        cache[resource] = entry
        return entry
    }

    static func makeMaterial(_ def: MaterialLibrary.Def, name: String) -> SCNMaterial {
        let m = SCNMaterial()
        m.name = name
        m.lightingModel = .physicallyBased
        m.diffuse.contents = UIColor(hex: def.color)
        m.metalness.contents = def.metalness
        m.roughness.contents = def.roughness
        if let cc = def.clearcoat, cc > 0 {
            m.clearCoat.contents = cc
            m.clearCoatRoughness.contents = 0.06
        }
        if let e = def.emission {
            m.emission.contents = UIColor(hex: e)
            m.emission.intensity = CGFloat(def.emissionStrength ?? 1)
        }
        if let o = def.opacity, o < 1 {
            m.transparency = CGFloat(o)
            m.blendMode = .alpha
            m.writesToDepthBuffer = false
        }
        m.isDoubleSided = false
        return m
    }

    static func applyBodyColor(_ hex: String, to material: SCNMaterial?) {
        material?.diffuse.contents = UIColor(hex: hex)
    }
}

extension UIColor {
    convenience init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        guard s.count == 6 else {
            self.init(white: 0.5, alpha: 1)
            return
        }
        self.init(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                  blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
}
