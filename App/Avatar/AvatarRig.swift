import SceneKit
import SalBloxKit

/// Roblox thumbnail OBJ is one frozen pose in world space — splitting by `g PlayerN` cannot be
/// rotated like an in-game rig without rebaking vertices. Idle motion applies to the whole mesh only.
enum AvatarRig {
    static func build(model: AvatarModel, r6: Bool) -> (root: SCNNode, min: [Float], max: [Float]) {
        _ = r6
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
        let shell = SCNNode()
        let body = SCNNode(geometry: geometry)
        body.name = "mesh"
        body.position = SCNVector3(-(b.min[0] + b.max[0]) / 2, -(b.min[1] + b.max[1]) / 2, -(b.min[2] + b.max[2]) / 2)
        let motion = SCNNode()
        motion.name = "motion"
        motion.addChildNode(body)
        shell.addChildNode(motion)
        return (shell, b.min, b.max)
    }

    private static func motionNode(in root: SCNNode) -> SCNNode {
        root.childNode(withName: "motion", recursively: true) ?? root
    }

    static func idle(on root: SCNNode, r6: Bool) {
        _ = r6
        stopMotion(in: root)
        let n = motionNode(in: root)
        n.eulerAngles = .zero
        n.scale = SCNVector3(1, 1, 1)

        let inhale = SCNAction.scale(to: 1.006, duration: 1.6)
        let exhale = SCNAction.scale(to: 1.0, duration: 1.6)
        inhale.timingMode = .easeInEaseOut
        exhale.timingMode = .easeInEaseOut

        let shift = SCNAction.rotateBy(x: 0, y: 0, z: 0.012, duration: 2.8)
        let back = SCNAction.rotateBy(x: 0, y: 0, z: -0.024, duration: 5.6)
        let center = SCNAction.rotateBy(x: 0, y: 0, z: 0.012, duration: 2.8)
        shift.timingMode = .easeInEaseOut
        back.timingMode = .easeInEaseOut
        center.timingMode = .easeInEaseOut

        n.runAction(.repeatForever(.sequence([inhale, exhale])), forKey: "idle-breathe")
        n.runAction(.repeatForever(.sequence([shift, back, center])), forKey: "idle-sway")
    }

    static func emoteWave(on root: SCNNode, r6: Bool) {
        _ = r6
        stopMotion(in: root)
        let n = motionNode(in: root)
        n.eulerAngles = .zero
        n.scale = SCNVector3(1, 1, 1)

        let lean = SCNAction.rotateTo(x: 0, y: 0, z: 0.06, duration: 0.25)
        let wiggle = SCNAction.sequence([
            .rotateBy(x: 0, y: 0, z: 0.05, duration: 0.18),
            .rotateBy(x: 0, y: 0, z: -0.1, duration: 0.36),
            .rotateBy(x: 0, y: 0, z: 0.05, duration: 0.18),
        ])
        let upright = SCNAction.rotateTo(x: 0, y: 0, z: 0, duration: 0.3)
        lean.timingMode = .easeOut
        upright.timingMode = .easeInEaseOut
        n.runAction(.sequence([lean, wiggle, upright])) { idle(on: root, r6: r6) }
    }

    private static func stopMotion(in root: SCNNode) {
        root.removeAllActions()
        root.enumerateChildNodes { node, _ in node.removeAllActions() }
    }
}