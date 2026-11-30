import SceneKit
import SalBloxKit
import simd

struct RobloxMotion {
    var fps: Double
    var parents: [String: String]
    var frames: [[String: SIMD4<Float>]]

    static func load(_ folder: URL) -> RobloxMotion? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("motion.json")),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let raw = o["frames"] as? [[String: Any]], raw.count > 1 else { return nil }
        let fps = (o["fps"] as? NSNumber)?.doubleValue ?? 30
        let parents = o["parents"] as? [String: String] ?? [:]
        var frames: [[String: SIMD4<Float>]] = []
        for fr in raw {
            var bones: [String: SIMD4<Float>] = [:]
            for (name, value) in fr {
                guard let nums = value as? [Any], nums.count == 4 else { continue }
                let q = nums.compactMap { ($0 as? NSNumber)?.floatValue }
                guard q.count == 4 else { continue }
                bones[name] = SIMD4(q[0], q[1], q[2], q[3])
            }
            if !bones.isEmpty { frames.append(bones) }
        }
        guard frames.count > 1 else { return nil }
        return RobloxMotion(fps: fps > 0 ? fps : 30, parents: parents, frames: frames)
    }
}

/// Plays Roblox's own bone curves (`asset-thumbnail-animated`) on the thumbnail mesh.
/// Each part stays in its baked pose and only receives the rotation delta from frame 0, around its joint.
enum AvatarRig {
    /// Normalized (x, y) of R15 bones in an official idle thumbnail. Left is low x.
    private static let r15: [(String, SIMD2<Float>)] = [
        ("Head", SIMD2(0.53, 1)),
        ("LeftUpperArm", SIMD2(0.03, 0.74)),
        ("RightUpperArm", SIMD2(1, 0.72)),
        ("UpperTorso", SIMD2(0.52, 0.69)),
        ("LeftLowerArm", SIMD2(0.02, 0.60)),
        ("RightLowerArm", SIMD2(1, 0.58)),
        ("LeftHand", SIMD2(0, 0.46)),
        ("LowerTorso", SIMD2(0.52, 0.46)),
        ("RightHand", SIMD2(0.99, 0.44)),
        ("LeftUpperLeg", SIMD2(0.33, 0.32)),
        ("RightUpperLeg", SIMD2(0.68, 0.32)),
        ("LeftLowerLeg", SIMD2(0.30, 0.15)),
        ("RightLowerLeg", SIMD2(0.67, 0.14)),
        ("LeftFoot", SIMD2(0.29, 0)),
        ("RightFoot", SIMD2(0.66, 0)),
    ]

    private static let r6: [(String, SIMD2<Float>)] = [
        ("Head", SIMD2(0.53, 1)),
        ("LeftUpperArm", SIMD2(0.03, 0.74)),
        ("RightUpperArm", SIMD2(1, 0.72)),
        ("UpperTorso", SIMD2(0.52, 0.69)),
        ("LeftUpperLeg", SIMD2(0.33, 0.32)),
        ("RightUpperLeg", SIMD2(0.68, 0.32)),
    ]

    static func build(model: AvatarModel, motion: RobloxMotion?) -> (root: SCNNode, min: [Float], max: [Float]) {
        let mesh = model.mesh
        let b = mesh.bounds
        let shell = SCNNode()
        let cx = (b.min[0] + b.max[0]) / 2, cy = (b.min[1] + b.max[1]) / 2, cz = (b.min[2] + b.max[2]) / 2
        shell.position = SCNVector3(-cx, -cy, -cz)

        guard let motion, let rig = assemble(model: model, motion: motion) else {
            let body = SCNNode(geometry: geometry(mesh: mesh, parts: mesh.parts, model: model))
            shell.addChildNode(body)
            return (shell, b.min, b.max)
        }
        shell.addChildNode(rig)
        return (shell, b.min, b.max)
    }

    static func play(_ motion: RobloxMotion, on root: SCNNode) {
        let duration = Double(motion.frames.count) / motion.fps
        guard duration > 0 else { return }
        var names = Set(motion.parents.keys)
        names.formUnion(motion.parents.values)
        if let first = motion.frames.first { names.formUnion(first.keys) }
        for name in names {
            guard let node = root.childNode(withName: name, recursively: true) else { continue }
            var values: [NSValue] = []
            for fr in motion.frames {
                let q = fr[name] ?? SIMD4<Float>(0, 0, 0, 1)
                values.append(NSValue(scnVector4: SCNVector4(q.x, q.y, q.z, q.w)))
            }
            let anim = CAKeyframeAnimation(keyPath: "orientation")
            anim.values = values
            anim.duration = duration
            anim.repeatCount = .infinity
            anim.calculationMode = .linear
            anim.isRemovedOnCompletion = false
            anim.fillMode = .both
            let wrapped = SCNAnimation(caAnimation: anim)
            wrapped.repeatCount = .infinity
            wrapped.isRemovedOnCompletion = false
            node.addAnimation(wrapped, forKey: "rbx")
        }
    }

    private static func assemble(model: AvatarModel, motion: RobloxMotion) -> SCNNode? {
        let mesh = model.mesh
        var groups: [String: [Mesh.Part]] = [:]
        for part in mesh.parts where !part.group.isEmpty {
            groups[part.group, default: []].append(part)
        }
        let players = groups.keys.filter { $0.hasPrefix("Player") }
        guard players.count >= 4 else { return nil }

        var centroids: [String: SIMD3<Float>] = [:]
        var boxes: [String: (SIMD3<Float>, SIMD3<Float>)] = [:]
        for name in players {
            let box = bounds(mesh.positions, groups[name]!)
            boxes[name] = box
            centroids[name] = (box.0 + box.1) * 0.5
        }
        let assign = match(centroids, small: players.count <= 8)
        guard assign.values.contains("Head"), assign.values.contains("UpperTorso") else { return nil }

        var bones = Set(assign.values)
        bones.formUnion(motion.parents.keys)
        bones.formUnion(motion.parents.values)
        var parents: [String: String] = [:]
        for (child, parent) in motion.parents where bones.contains(child) && bones.contains(parent) {
            parents[child] = parent
        }
        if parents["UpperTorso"] == nil, bones.contains("LowerTorso") { parents["UpperTorso"] = "LowerTorso" }

        var boneBox: [String: (SIMD3<Float>, SIMD3<Float>)] = [:]
        var boneCenter: [String: SIMD3<Float>] = [:]
        for (group, bone) in assign {
            guard let box = boxes[group] else { continue }
            if let have = boneBox[bone] {
                let lo = simd_min(have.0, box.0), hi = simd_max(have.1, box.1)
                boneBox[bone] = (lo, hi)
                boneCenter[bone] = (lo + hi) * 0.5
            } else {
                boneBox[bone] = box
                boneCenter[bone] = centroids[group]
            }
        }

        var joint: [String: SIMD3<Float>] = [:]
        for name in bones {
            guard let box = boneBox[name] else { continue }
            if let p = parents[name], let from = boneCenter[p] {
                joint[name] = clamp(from, box.0, box.1)
            } else {
                joint[name] = boneCenter[name] ?? (box.0 + box.1) * 0.5
            }
        }
        var missing = Array(bones.filter { joint[$0] == nil })
        var spins = 0
        while !missing.isEmpty && spins < 24 {
            spins += 1
            var later: [String] = []
            for name in missing {
                let kids = parents.compactMap { child, parent in parent == name ? joint[child] : nil }
                if let p = parents[name] {
                    if let pj = joint[p] {
                        joint[name] = kids.isEmpty ? pj : kids.reduce(SIMD3<Float>.zero, +) / Float(kids.count)
                    } else {
                        later.append(name)
                    }
                } else if !kids.isEmpty {
                    joint[name] = kids.reduce(SIMD3<Float>.zero, +) / Float(kids.count)
                } else {
                    later.append(name)
                }
            }
            if later.count == missing.count { return nil }
            missing = later
        }

        var nodes: [String: SCNNode] = [:]
        for name in bones {
            let n = SCNNode()
            n.name = name
            nodes[name] = n
        }
        for (name, node) in nodes {
            let j = joint[name] ?? .zero
            if let parent = parents[name], let pnode = nodes[parent] {
                node.position = SCNVector3(j - (joint[parent] ?? j))
                pnode.addChildNode(node)
            }
        }
        let rootName = nodes["LowerTorso"] != nil ? "LowerTorso" : "UpperTorso"
        guard let root = nodes[rootName] else { return nil }
        if root.parent == nil {
            root.position = SCNVector3(joint[rootName] ?? .zero)
        }
        let holder = SCNNode()
        holder.addChildNode(root)

        for (group, bone) in assign {
            guard let pivot = nodes[bone], let geo = geometry(mesh: mesh, parts: groups[group] ?? [], model: model) else { continue }
            let piece = SCNNode(geometry: geo)
            let j = joint[bone] ?? .zero
            piece.position = SCNVector3(-j.x, -j.y, -j.z)
            pivot.addChildNode(piece)
        }
        for (group, parts) in groups where group.hasPrefix("Handle") {
            guard let head = nodes["Head"], let geo = geometry(mesh: mesh, parts: parts, model: model) else { continue }
            let piece = SCNNode(geometry: geo)
            let j = joint["Head"] ?? .zero
            piece.position = SCNVector3(-j.x, -j.y, -j.z)
            head.addChildNode(piece)
        }
        let claimed = Set(assign.keys).union(groups.keys.filter { $0.hasPrefix("Handle") })
        for (group, parts) in groups where !claimed.contains(group) {
            guard let geo = geometry(mesh: mesh, parts: parts, model: model) else { continue }
            holder.addChildNode(SCNNode(geometry: geo))
        }
        let loose = mesh.parts.filter { $0.group.isEmpty }
        if let geo = geometry(mesh: mesh, parts: loose, model: model) {
            holder.addChildNode(SCNNode(geometry: geo))
        }
        return holder
    }

    private static func match(_ centroids: [String: SIMD3<Float>], small: Bool) -> [String: String] {
        let layout = small ? r6 : r15
        let pts = centroids.values
        let minX = pts.map(\.x).min() ?? 0, maxX = pts.map(\.x).max() ?? 1
        let minY = pts.map(\.y).min() ?? 0, maxY = pts.map(\.y).max() ?? 1
        let sx = max(maxX - minX, 0.001), sy = max(maxY - minY, 0.001)
        func norm(_ p: SIMD3<Float>) -> SIMD2<Float> { SIMD2((p.x - minX) / sx, (p.y - minY) / sy) }
        var used: Set<String> = []
        var out: [String: String] = [:]
        let order = centroids.keys.sorted { a, b in
            let pa = norm(centroids[a]!), pb = norm(centroids[b]!)
            let ea = max(pa.y, 1 - pa.y, pa.x, 1 - pa.x)
            let eb = max(pb.y, 1 - pb.y, pb.x, 1 - pb.x)
            return ea > eb
        }
        for group in order {
            let p = norm(centroids[group]!)
            guard let best = layout.filter({ !used.contains($0.0) }).min(by: { simd_distance($0.1, p) < simd_distance($1.1, p) }) else { continue }
            used.insert(best.0)
            out[group] = best.0
        }
        return out
    }

    private static func bounds(_ positions: [Float], _ parts: [Mesh.Part]) -> (SIMD3<Float>, SIMD3<Float>) {
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        for part in parts {
            for index in part.indices {
                let i = Int(index) * 3
                guard i + 2 < positions.count else { continue }
                let p = SIMD3(positions[i], positions[i + 1], positions[i + 2])
                lo = simd_min(lo, p)
                hi = simd_max(hi, p)
            }
        }
        return (lo, hi)
    }

    private static func clamp(_ p: SIMD3<Float>, _ lo: SIMD3<Float>, _ hi: SIMD3<Float>) -> SIMD3<Float> {
        simd_min(simd_max(p, lo), hi)
    }

    private static func geometry(mesh: Mesh, parts: [Mesh.Part], model: AvatarModel) -> SCNGeometry? {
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
        let geo = SCNGeometry(sources: [source(mesh.positions, .vertex, 3), source(mesh.normals, .normal, 3),
                                        source(mesh.uvs, .texcoord, 2)], elements: elements)
        geo.materials = parts.map { part in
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
        return geo
    }
}