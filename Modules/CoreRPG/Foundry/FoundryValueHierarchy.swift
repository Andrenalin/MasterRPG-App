// @copyright André Trettin

import Foundation

/// One component in the editable hierarchy of a Foundry JSON value or dotted rule path.
public struct FoundryValueNode: Equatable, Sendable {
    public let component: String
    public let pathComponents: [String]
    public let value: FoundryJSONValue?
    public let children: [FoundryValueNode]

    public init(
        component: String,
        pathComponents: [String],
        value: FoundryJSONValue?,
        children: [FoundryValueNode]
    ) {
        self.component = component
        self.pathComponents = pathComponents
        self.value = value
        self.children = children
    }

    public var path: String {
        pathComponents.joined(separator: ".")
    }

    public var valueCount: Int {
        (value == nil ? 0 : 1) + children.reduce(0) { $0 + $1.valueCount }
    }
}

/// Builds deterministic nested groups instead of exposing implementation paths as dotted labels.
///
/// For example, `attributes.body.base = 5` becomes the group `attributes`, containing the group
/// `body`, containing the editable value `base = 5`.
public enum FoundryValueHierarchy {
    public static func nodes(from value: FoundryJSONValue) -> [FoundryValueNode] {
        switch value {
        case .object(let object):
            return object.keys.sorted(by: componentSort).compactMap { component in
                object[component].map {
                    node(from: $0, component: component, parentPath: [])
                }
            }
        case .array(let values):
            return values.enumerated().map { index, value in
                node(from: value, component: String(index), parentPath: [])
            }
        default:
            return [
                FoundryValueNode(
                    component: "value",
                    pathComponents: [],
                    value: value,
                    children: []
                )
            ]
        }
    }

    /// The most components of a dotted path that become nesting levels.
    static let maximumPathComponents = 64

    public static func nodes(from values: [FoundryRuleValue]) -> [FoundryValueNode] {
        var root = NodeBuilder()
        for value in values {
            var components = value.path
                .split(separator: ".", omittingEmptySubsequences: true)
                .map(String.init)
            guard !components.isEmpty else { continue }
            // `insert` recurses once per component and `materialized` copies the path at every
            // level: a key with tens of thousands of dots overflowed the stack. An over-long path
            // stays one literal component. See CODE_AUDIT_28 §6.4.
            if components.count > maximumPathComponents { components = [value.path] }
            root.insert(value.value, at: ArraySlice(components))
        }
        return root.materializedChildren(parentPath: [])
    }
}

private extension FoundryValueHierarchy {
    struct NodeBuilder {
        var value: FoundryJSONValue?
        var children: [String: NodeBuilder] = [:]

        mutating func insert(_ value: FoundryJSONValue, at components: ArraySlice<String>) {
            guard let component = components.first else {
                self.value = value
                return
            }
            // Taken out of the dictionary before it is changed: a copy held there would force the
            // child's own dictionary to be copied on the first insert. See CODE_AUDIT_26 §7.36.
            var child = children.removeValue(forKey: component) ?? NodeBuilder()
            child.insert(value, at: components.dropFirst())
            children[component] = child
        }

        func materializedChildren(parentPath: [String]) -> [FoundryValueNode] {
            children.keys.sorted(by: FoundryValueHierarchy.componentSort).compactMap { component in
                children[component]?.materialized(
                    component: component,
                    parentPath: parentPath
                )
            }
        }

        func materialized(component: String, parentPath: [String]) -> FoundryValueNode {
            let path = parentPath + [component]
            return FoundryValueNode(
                component: component,
                pathComponents: path,
                value: value,
                children: materializedChildren(parentPath: path)
            )
        }
    }

    static func node(
        from value: FoundryJSONValue,
        component: String,
        parentPath: [String]
    ) -> FoundryValueNode {
        let path = parentPath + [component]
        switch value {
        case .object(let object):
            let children = object.keys.sorted(by: componentSort).compactMap { childComponent in
                object[childComponent].map {
                    node(from: $0, component: childComponent, parentPath: path)
                }
            }
            return FoundryValueNode(
                component: component,
                pathComponents: path,
                value: nil,
                children: children
            )
        case .array(let values):
            let children = values.enumerated().map { index, child in
                node(from: child, component: String(index), parentPath: path)
            }
            return FoundryValueNode(
                component: component,
                pathComponents: path,
                value: nil,
                children: children
            )
        default:
            return FoundryValueNode(
                component: component,
                pathComponents: path,
                value: value,
                children: []
            )
        }
    }

    /// Numbers first in numeric order, then text. Comparing a number with text as strings was no
    /// strict order ("10" < "1a" < "9" < "10"), so mixed keys sorted differently per run.
    /// See CODE_AUDIT_31 §5.47.
    static func componentSort(_ lhs: String, _ rhs: String) -> Bool {
        switch (UInt(lhs), UInt(rhs)) {
        case let (lhsNumber?, rhsNumber?):
            lhsNumber != rhsNumber ? lhsNumber < rhsNumber : lhs < rhs
        case (.some, nil):
            true
        case (nil, .some):
            false
        case (nil, nil):
            lhs < rhs
        }
    }
}
