import SceneKit
import SalBloxKit

enum AvatarRig {
    enum Role: String {
        case head, torso, leftArm, rightArm, leftLeg, rightLeg
        case upperTorso, lowerTorso
        case leftUpperArm, rightUpperArm, leftLowerArm, rightLowerArm, leftHand, rightHand
        case leftUpperLeg, rightUpperLeg, leftLowerLeg, rightLowerLeg, leftFoot, rightFoot
        case accessory
    }

    static func role(for group: String, r6: Bool) -> Role? {
        guard group.hasPrefix("Player") else {
            return group.hasPrefix("Handle") ? .accessory : nil
        }
        guard let n = Int(group.dropFirst(6)) else { return nil }
        if r6 {
            switch n {
            case 6: return .head
            case 5: return .torso
            case 4: return .leftArm
            case 3: return .rightArm
            case 2: return .leftLeg
            case 1: return .rightLeg
            default: return .accessory
            }
        }
        switch n {
        case 1: return .head
        case 3: return .lowerTorso
        case 7: return .upperTorso
        case 11: return .leftUpperArm
        case 10: return .rightUpperArm
        case 13: return .leftLowerArm
        case 12: return .rightLowerArm
        case 15: return .leftHand
        case 14: return .rightHand
        case 6: return .leftUpperLeg
        case 2: return .rightUpperLeg
        case 8: return .leftLowerLeg
        case 4: return .rightLowerLeg
        case 9: return .leftFoot
        case 5: return .rightFoot
        default: return .accessory
        }
    }

    static func build(model: AvatarModel, r6: Bool) -> (root: SCNNode, min: [Float], max: [Float]) {
        let mesh = model.mesh
        let bounds = mesh.bounds
        var byGroup: [String: [Mesh.Part]] = [:]
        for part in mesh.parts {
            let g = part.group.isEmpty ? "Player1" : part.group
            byGroup[g, default: []].append(part)
        }
        if !byGroup.keys.contains(where: { $0.hasPrefix("Player") }) {
            return buildFlat(model: model)
        }

        func geometry(for parts: [Mesh.Part]) -> SCNGeometry? {
            guard !parts.isEmpty else { return nil }
            func source(_ values: [Float], _ semantic: SCNGeometrySource.Semantic, _ width: Int) -> SCNGeometrySource {
                let data = values.withUnsafeBufferPointer { Data(buffer: $0) }
                return SCNGeometrySource(data: data, semantic: semantic, vectorCount: values.count / width, usesFloatComponents: true,
                                         componentsPerVector: width, bytesPerComponent: MemoryLayout<Float>.size, dataOffset: 0,
                                         dataStride: MemoryLayout<Float>.size * width)
            }
            let elements = parts.map { part in
                SCNGeometryElement(data: part.indices.withUnsafeBufferPointer { Data(buffer: $0) }, primitiveType: .triangles,
                                   primitiveCount: part.indices.count / 3, bytesPerIndex: MemoryLayout<Int32>.size)
            }
            let g = SCNGeometry(sources: [source(mesh.positions, .vertex, 3), source(mesh.normals, .normal, 3),
                                            source(mesh.uvs, .texcoord, 2)], elements: elements)
            g.materials = parts.map { part in
                let m = SCNMaterial()
                m.lightingModel = .lambert
                m.isDoubleSided = true
                let info = model.materials[part.material]
                if let file = info?.texture, let picture = model.pictures[file] {
                    m.diffuse.contents = picture
                    m.diffuse.mipFilter = .linear
                } else if let c = info?.colour {
                    m.diffuse.contents = UIColor(red: CGFloat(c[0]), green: CGFloat(c[1]), blue: CGFloat(c[2]), alpha: 1)
                }
                return m
            }
            return g
        }

        let lo = bounds.min, hi = bounds.max
        let center = SCNVector3(-(lo[0] + hi[0]) / 2, -(lo[1] + hi[1]) / 2, -(lo[2] + hi[2]) / 2)
        let root = SCNNode()
        root.position = center

        var nodes: [Role: SCNNode] = [:]
        func node(_ role: Role) -> SCNNode {
            if let n = nodes[role] { return n }
            let n = SCNNode()
            n.name = role.rawValue
            nodes[role] = n
            return n
        }

        for (group, parts) in byGroup {
            guard let geo = geometry(for: parts) else { continue }
            let piece = SCNNode(geometry: geo)
            if let role = role(for: group, r6: r6) {
                node(role).addChildNode(piece)
            } else {
                root.addChildNode(piece)
            }
        }

        if r6 {
            let hips = node(.torso)
            hips.addChildNode(node(.head))
            hips.addChildNode(node(.leftArm))
            hips.addChildNode(node(.rightArm))
            hips.addChildNode(node(.leftLeg))
            hips.addChildNode(node(.rightLeg))
            root.addChildNode(hips)
            if let hat = nodes[.accessory] { node(.head).addChildNode(hat) }
        } else {
            let hips = node(.lowerTorso)
            let chest = node(.upperTorso)
            hips.addChildNode(chest)
            chest.addChildNode(node(.head))
            chest.addChildNode(node(.leftUpperArm))
            chest.addChildNode(node(.rightUpperArm))
            node(.leftUpperArm).addChildNode(node(.leftLowerArm))
            node(.rightUpperArm).addChildNode(node(.rightLowerArm))
            node(.leftLowerArm).addChildNode(node(.leftHand))
            node(.rightLowerArm).addChildNode(node(.rightHand))
            hips.addChildNode(node(.leftUpperLeg))
            hips.addChildNode(node(.rightUpperLeg))
            node(.leftUpperLeg).addChildNode(node(.leftLowerLeg))
            node(.rightUpperLeg).addChildNode(node(.rightLowerLeg))
            node(.leftLowerLeg).addChildNode(node(.leftFoot))
            node(.rightLowerLeg).addChildNode(node(.rightFoot))
            root.addChildNode(hips)
            if let hat = nodes[.accessory] { node(.head).addChildNode(hat) }
        }

        pivotParts(in: root, r6: r6, height: hi[1] - lo[1])
        return (root, lo, hi)
    }

    private static func buildFlat(model: AvatarModel) -> (root: SCNNode, min: [Float], max: [Float]) {
        let mesh = model.mesh
        func source(_ values: [Float], _ semantic: SCNGeometrySource.Semantic, _ width: Int) -> SCNGeometrySource {
            let data = values.withUnsafeBufferPointer { Data(buffer: $0) }
            return SCNGeometrySource(data: data, semantic: semantic, vectorCount: values.count / width, usesFloatComponents: true,
                                     componentsPerVector: width, bytesPerComponent: MemoryLayout<Float>.size, dataOffset: 0,
                                     dataStride: MemoryLayout<Float>.size * width)
        }
        let elements = mesh.parts.map { part in
            SCNGeometryElement(data: part.indices.withUnsafeBufferPointer { Data(buffer: $0) }, primitiveType: .triangles,
                               primitiveCount: part.indices.count / 3, bytesPerIndex: MemoryLayout<Int32>.size)
        }
        let geometry = SCNGeometry(sources: [source(mesh.positions, .vertex, 3), source(mesh.normals, .normal, 3),
                                             source(mesh.uvs, .texcoord, 2)], elements: elements)
        geometry.materials = mesh.parts.map { part in
            let m = SCNMaterial()
            m.lightingModel = .lambert
            m.isDoubleSided = true
            let info = model.materials[part.material]
            if let file = info?.texture, let picture = model.pictures[file] {
                m.diffuse.contents = picture
                m.diffuse.mipFilter = .linear
            } else if let c = info?.colour {
                m.diffuse.contents = UIColor(red: CGFloat(c[0]), green: CGFloat(c[1]), blue: CGFloat(c[2]), alpha: 1)
            }
            return m
        }
        let b = mesh.bounds
        let root = SCNNode(geometry: geometry)
        root.name = "body"
        root.position = SCNVector3(-(b.min[0] + b.max[0]) / 2, -(b.min[1] + b.max[1]) / 2, -(b.min[2] + b.max[2]) / 2)
        return (root, b.min, b.max)
    }

    private static func pivotParts(in root: SCNNode, r6: Bool, height: Float) {
        let h = height * 0.08
        func shift(_ name: String, y: Float) {
            root.childNode(withName: name, recursively: true)?.position.y = y
        }
        if r6 {
            shift("head", y: h * 2.2)
            shift("leftArm", y: h * 1.6); shift("rightArm", y: h * 1.6)
            shift("leftLeg", y: -h * 1.2); shift("rightLeg", y: -h * 1.2)
        } else {
            shift("upperTorso", y: h * 0.9)
            shift("head", y: h * 2.4)
            ["leftUpperArm", "rightUpperArm"].forEach { shift($0, y: h * 1.8) }
            ["leftLowerArm", "rightLowerArm"].forEach { shift($0, y: -h * 0.5) }
            ["leftUpperLeg", "rightUpperLeg"].forEach { shift($0, y: -h * 0.8) }
            ["leftLowerLeg", "rightLowerLeg"].forEach { shift($0, y: -h * 1.1) }
        }
    }

    static func idle(on root: SCNNode, r6: Bool) {
        root.removeAllActions()
        root.childNodes.forEach { $0.removeAllActions() }

        if root.geometry != nil {
            let up = SCNAction.scale(to: 1.01, duration: 1.4)
            let down = SCNAction.scale(to: 1.0, duration: 1.4)
            up.timingMode = .easeInEaseOut
            down.timingMode = .easeInEaseOut
            root.runAction(.repeatForever(.sequence([up, down])))
            return
        }

        func sway(_ name: String, axis: String, a: Float, d: TimeInterval) {
            guard let n = root.childNode(withName: name, recursively: true) else { return }
            let half = a / 2
            let fwd = SCNAction.rotateBy(x: axis == "x" ? CGFloat(half) : 0, y: axis == "y" ? CGFloat(half) : 0,
                                         z: axis == "z" ? CGFloat(half) : 0, duration: d)
            let back = SCNAction.rotateBy(x: axis == "x" ? CGFloat(-half) : 0, y: axis == "y" ? CGFloat(-half) : 0,
                                          z: axis == "z" ? CGFloat(-half) : 0, duration: d)
            fwd.timingMode = .easeInEaseOut
            back.timingMode = .easeInEaseOut
            n.runAction(.repeatForever(.sequence([fwd, back])))
        }

        func breathe(_ name: String) {
            guard let n = root.childNode(withName: name, recursively: true) else { return }
            let up = SCNAction.scale(to: 1.012, duration: 1.35)
            let down = SCNAction.scale(to: 1.0, duration: 1.35)
            up.timingMode = .easeInEaseOut
            down.timingMode = .easeInEaseOut
            n.runAction(.repeatForever(.sequence([up, down])))
        }

        sway("head", axis: "z", a: 0.04, d: 2.8)
        breathe(r6 ? "torso" : "upperTorso")
        sway("leftArm", axis: "x", a: 0.07, d: 2.2)
        sway("rightArm", axis: "x", a: -0.07, d: 2.2)
        if !r6 {
            sway("leftUpperArm", axis: "x", a: 0.06, d: 2.4)
            sway("rightUpperArm", axis: "x", a: -0.06, d: 2.4)
            sway("leftLowerArm", axis: "x", a: 0.04, d: 2.6)
            sway("rightLowerArm", axis: "x", a: -0.04, d: 2.6)
        }
        sway("accessory", axis: "z", a: 0.03, d: 3.1)
    }

    static func emoteWave(on root: SCNNode, r6: Bool) {
        if root.geometry != nil {
            let lean = SCNAction.rotateTo(x: 0, y: 0, z: 0.12, duration: 0.3)
            let wiggle = SCNAction.sequence([
                .rotateBy(x: 0, y: 0, z: 0.1, duration: 0.2),
                .rotateBy(x: 0, y: 0, z: -0.2, duration: 0.4),
                .rotateTo(x: 0, y: 0, z: 0, duration: 0.35),
            ])
            root.runAction(.sequence([lean, wiggle])) { idle(on: root, r6: r6) }
            return
        }
        let arm = r6 ? "rightArm" : "rightUpperArm"
        guard let n = root.childNode(withName: arm, recursively: true) else {
            idle(on: root, r6: r6)
            return
        }
        n.removeAllActions()
        let up = SCNAction.rotateTo(x: -1.25, y: 0, z: 0.35, duration: 0.35)
        let w1 = SCNAction.rotateBy(x: 0, y: 0, z: 0.22, duration: 0.22)
        let w2 = SCNAction.rotateBy(x: 0, y: 0, z: -0.44, duration: 0.44)
        let rest = SCNAction.rotateTo(x: 0, y: 0, z: 0, duration: 0.45)
        n.runAction(.sequence([up, .repeat(w1, count: 2), w2, rest])) {
            idle(on: root, r6: r6)
        }
        if !r6, let lower = root.childNode(withName: "rightLowerArm", recursively: true) {
            lower.runAction(.sequence([
                .rotateTo(x: -0.55, y: 0, z: 0, duration: 0.35),
                .wait(duration: 1.35),
                .rotateTo(x: 0, y: 0, z: 0, duration: 0.35),
            ]))
        }
    }
}