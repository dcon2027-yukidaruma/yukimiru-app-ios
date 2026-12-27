import SceneKit
import UIKit

@MainActor
enum RoofModel {
    private static let halfWidth: Float = 3.35
    private static let halfLength: Float = 4.25
    private static let ridgeHeight: Float = 5.8
    private static let eaveHeight: Float = 3.7

    static func makeHouse() -> SCNNode {
        let house = SCNNode()
        let siding = material(225, 216, 198)
        let trim = material(243, 238, 229)
        let frame = material(52, 72, 88)
        let glass = material(143, 183, 203)
        let concrete = material(176, 190, 196)
        let roof = material(68, 96, 113)

        @discardableResult
        func box(
            _ material: SCNMaterial, _ width: Float, _ height: Float, _ length: Float,
            at center: SCNVector3, in parent: SCNNode? = nil
        ) -> SCNNode {
            let geometry = SCNBox(
                width: CGFloat(width), height: CGFloat(height), length: CGFloat(length),
                chamferRadius: 0)
            geometry.materials = [material]
            let node = SCNNode(geometry: geometry)
            node.position = center
            (parent ?? house).addChildNode(node)
            return node
        }

        box(material(174, 191, 199), 10.3, 0.20, 12.2, at: SCNVector3(0, -0.20, 0))
        box(material(224, 233, 235), 10.3, 0.12, 12.2, at: SCNVector3(0, -0.04, 0))
        box(concrete, 6.18, 0.25, 8.18, at: SCNVector3(0, 0.185, 0))

        let gable = UIBezierPath()
        gable.move(to: CGPoint(x: -3, y: 0.3))
        gable.addLine(to: CGPoint(x: 3, y: 0.3))
        gable.addLine(to: CGPoint(x: 3, y: 3.9))
        gable.addLine(to: CGPoint(x: 0, y: 5.65))
        gable.addLine(to: CGPoint(x: -3, y: 3.9))
        gable.close()
        let body = SCNShape(path: gable, extrusionDepth: 8)
        body.materials = [siding]
        house.addChildNode(SCNNode(geometry: body))

        let signs: [Float] = [-1, 1]
        for sign in signs {
            for row in 0..<8 {
                let y = 0.63 + 0.43 * Float(row)
                box(trim, 6.02, 0.035, 0.035, at: SCNVector3(0, y, sign * 4.01))
                box(trim, 0.035, 0.035, 8.02, at: SCNVector3(sign * 3.01, y, 0))
            }
            for z in [-4 as Float, 4] {
                box(trim, 0.13, 3.55, 0.13, at: SCNVector3(sign * 3, 2.1, z))
            }

            let rise = ridgeHeight - eaveHeight
            let pitch = atan2(rise, halfWidth)
            let boardWidth = hypot(halfWidth, rise)
            let thickness: Float = 0.18
            let center = SCNVector3(
                sign * (halfWidth / 2 - sin(pitch) * thickness / 2),
                (ridgeHeight + eaveHeight) / 2 - cos(pitch) * thickness / 2, 0)
            let board = box(roof, boardWidth, thickness, 2 * halfLength, at: center)
            board.eulerAngles.z = -sign * pitch
            box(frame, 0.16, 0.15, 2 * halfLength, at: SCNVector3(sign * halfWidth, eaveHeight - 0.075, 0))
            for z in [-halfLength, halfLength] {
                let fascia = box(trim, boardWidth, 0.14, 0.12, at: SCNVector3(center.x, center.y - 0.02, z))
                fascia.eulerAngles.z = -sign * pitch
            }
        }

        box(material(104, 119, 129), 0.26, 0.74, 0.30, at: SCNVector3(-1.25, 5.18, -2.55))
        box(frame, 0.40, 0.09, 0.43, at: SCNVector3(-1.25, 5.59, -2.55))
        box(frame, 1.18, 2.25, 0.16, at: SCNVector3(0.08, 1.425, 4.02))
        box(material(148, 106, 77), 1.02, 2.10, 0.19, at: SCNVector3(0.08, 1.425, 4.04))
        box(glass, 0.25, 0.80, 0.20, at: SCNVector3(0.27, 1.85, 4.05))
        box(frame, 0.12, 0.08, 0.24, at: SCNVector3(-0.26, 1.34, 4.04))
        box(concrete, 1.60, 0.18, 0.76, at: SCNVector3(0.08, 0.11, 4.43))
        box(concrete, 1.35, 0.15, 0.50, at: SCNVector3(0.08, 0.25, 4.21))

        func addWindow(at center: SCNVector3, width: Float, height: Float, side: Bool = false) {
            // Rotate the trim and mullions as a unit for the two side walls.
            let window = SCNNode()
            window.position = center
            window.eulerAngles.y =
                side
                ? (center.x > 0 ? .pi / 2 : -.pi / 2)
                : (center.z > 0 ? 0 : .pi)
            house.addChildNode(window)
            box(frame, width + 0.18, height + 0.18, 0.14, at: SCNVector3(0, 0, 0), in: window)
            box(glass, width, height, 0.15, at: SCNVector3(0, 0, 0.01), in: window)
            box(trim, 0.075, height, 0.18, at: SCNVector3(0, 0, 0.025), in: window)
            box(trim, width, 0.075, 0.18, at: SCNVector3(0, 0, 0.025), in: window)
            box(trim, width + 0.22, 0.10, 0.24, at: SCNVector3(0, -height / 2 - 0.05, 0), in: window)
        }

        for sign in signs {
            addWindow(at: SCNVector3(sign * 1.85, 1.75, 4.025), width: 1.15, height: 1.10)
            addWindow(at: SCNVector3(sign * 1.55, 2.05, -4.025), width: 1.30, height: 1.10)
            for z in [-2.7 as Float, 0, 2.7] {
                addWindow(at: SCNVector3(sign * 3.025, 2, z), width: 1.30, height: 1.10, side: true)
            }
        }
        addWindow(at: SCNVector3(0, 4.05, 4.025), width: 0.80, height: 0.85)
        return house.flattenedClone()
    }

    static func makeSnow(depth: Float) -> SCNGeometry {
        let divisions = 24
        let columns = divisions / 2
        let stride = columns + 1
        var positions: [SCNVector3] = []
        var normals: [SCNVector3] = []
        var indices: [UInt16] = []

        func base(_ x: Float) -> Float {
            ridgeHeight - (ridgeHeight - eaveHeight) * abs(x) / halfWidth
        }

        func smoothEdge(_ distance: Float) -> Float {
            let position = min(1, max(0, (1 - abs(distance)) / 0.18))
            return position * position * (3 - 2 * position)
        }

        // Taper snow toward the edges, and keep the model within the estimated depth.
        func surface(_ x: Float, _ z: Float) -> Float {
            let nx = x / halfWidth
            let nz = z / halfLength
            let drift = 0.90 + 0.055 * sin(nx * 2.1 + nz * 4.2) + 0.045 * cos(nz * 5.4 - nx * 3.2)
            return base(x) + depth * (0.32 + 0.68 * smoothEdge(nx) * smoothEdge(nz)) * drift
        }

        for slope in 0..<2 {
            let minimumX: Float = slope == 0 ? -halfWidth : 0
            let maximumX = minimumX + halfWidth
            let offset = positions.count
            for row in 0...divisions {
                let z = -halfLength + 2 * halfLength * Float(row) / Float(divisions)
                for column in 0...columns {
                    let x = minimumX + halfWidth * Float(column) / Float(columns)
                    let left = max(minimumX, x - 0.01)
                    let right = min(maximumX, x + 0.01)
                    let gradientX = (surface(right, z) - surface(left, z)) / (right - left)
                    let gradientZ = (surface(x, z + 0.01) - surface(x, z - 0.01)) / 0.02
                    let length = sqrt(1 + gradientX * gradientX + gradientZ * gradientZ)
                    positions.append(SCNVector3(x, surface(x, z), z))
                    normals.append(SCNVector3(-gradientX / length, 1 / length, -gradientZ / length))
                }
            }
            for row in 0..<divisions {
                for column in 0..<columns {
                    let start = UInt16(offset + row * stride + column)
                    let next = start + UInt16(stride)
                    indices += [start, next, start + 1, start + 1, next, next + 1]
                }
            }
        }

        // Each edge follows a clockwise path around the roof viewed from above.
        func addEdge(from a: SIMD2<Float>, to b: SIMD2<Float>, normal: SCNVector3) {
            let start = UInt16(positions.count)
            positions += [
                SCNVector3(a.x, base(a.x), a.y), SCNVector3(a.x, surface(a.x, a.y), a.y),
                SCNVector3(b.x, base(b.x), b.y), SCNVector3(b.x, surface(b.x, b.y), b.y),
            ]
            normals += Array(repeating: normal, count: 4)
            indices += [start, start + 1, start + 2, start + 2, start + 1, start + 3]
        }

        for segment in 0..<divisions {
            let a = Float(segment) / Float(divisions)
            let b = Float(segment + 1) / Float(divisions)
            let x0 = -halfWidth + 2 * halfWidth * a
            let x1 = -halfWidth + 2 * halfWidth * b
            let z0 = -halfLength + 2 * halfLength * a
            let z1 = -halfLength + 2 * halfLength * b
            addEdge(from: SIMD2(halfWidth, z0), to: SIMD2(halfWidth, z1), normal: SCNVector3(1, 0, 0))
            addEdge(from: SIMD2(-halfWidth, z1), to: SIMD2(-halfWidth, z0), normal: SCNVector3(-1, 0, 0))
            addEdge(from: SIMD2(x1, halfLength), to: SIMD2(x0, halfLength), normal: SCNVector3(0, 0, 1))
            addEdge(from: SIMD2(x0, -halfLength), to: SIMD2(x1, -halfLength), normal: SCNVector3(0, 0, -1))
        }

        let geometry = SCNGeometry(
            sources: [SCNGeometrySource(vertices: positions), SCNGeometrySource(normals: normals)],
            elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        geometry.materials = [material(244, 250, 255)]
        return geometry
    }

    private static func material(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .lambert
        material.diffuse.contents = UIColor(red: red / 255, green: green / 255, blue: blue / 255, alpha: 1)
        return material
    }
}
