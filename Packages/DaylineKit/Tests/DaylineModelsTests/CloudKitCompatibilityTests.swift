import SwiftData
import Testing

@testable import DaylineModels

/// Reflects over the schema and enforces the CloudKit rules in PROJECT.md §4.1.
struct CloudKitCompatibilityTests {
    let schema = Schema(versionedSchema: CurrentSchema.self)

    @Test func schemaContainsEveryModel() {
        #expect(
            Set(schema.entities.map(\.name))
                == ["Folder", "TaskList", "Tag", "TodoTask", "Subtask", "DismissedEvent", "Completion"])
    }

    @Test func noUniquenessConstraints() {
        for entity in schema.entities {
            #expect(entity.uniquenessConstraints.isEmpty, "\(entity.name) has uniqueness constraints")
            for attribute in entity.attributes {
                #expect(!attribute.isUnique, "\(entity.name).\(attribute.name) is unique")
                #expect(!attribute.options.contains(.unique), "\(entity.name).\(attribute.name) is unique")
            }
        }
    }

    @Test func everyAttributeIsOptionalOrDefaulted() {
        for entity in schema.entities {
            for attribute in entity.attributes {
                #expect(
                    attribute.isOptional || attribute.defaultValue != nil,
                    "\(entity.name).\(attribute.name) is neither optional nor defaulted")
            }
        }
    }

    @Test func everyRelationshipIsOptionalWithAnInverseAndNoDeny() {
        for entity in schema.entities {
            for relationship in entity.relationships {
                let name = "\(entity.name).\(relationship.name)"
                #expect(relationship.isOptional, "\(name) is not optional")
                #expect(relationship.inverseName != nil, "\(name) has no inverse")
                #expect(relationship.deleteRule != .deny, "\(name) uses .deny")
            }
        }
    }

    @Test func deleteRulesMatchTheSpec() throws {
        func rule(_ entity: String, _ relationship: String) throws -> Schema.Relationship.DeleteRule {
            let entity = try #require(schema.entities.first { $0.name == entity })
            return try #require(entity.relationshipsByName[relationship]).deleteRule
        }
        #expect(try rule("TaskList", "tasks") == .cascade)
        #expect(try rule("TodoTask", "subtasks") == .cascade)
        #expect(try rule("Folder", "lists") == .nullify)
        #expect(try rule("Tag", "tasks") == .nullify)
    }

    @Test func noImplicitTransformableArrays() {
        // Collections of values must be stored as explicit Data (see TodoTask.reminderOffsetsData).
        let attributes = schema.entities.flatMap { entity in entity.attributes.map { (entity.name, $0) } }
        for (entity, attribute) in attributes {
            #expect(!String(describing: attribute.valueType).hasPrefix("Array"), "\(entity).\(attribute.name)")
        }
    }
}
