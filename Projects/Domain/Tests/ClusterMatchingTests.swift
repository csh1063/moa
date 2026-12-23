//
//  ClusterMatchingTests.swift
//  DomainTests
//
//  Created by sanghyeon on 12/14/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import XCTest
@testable import Domain

final class ClusterMatchingTests: XCTestCase {

    func test_majorityOfPreviouslyClusteredMembers_returnsThatOwner() {
        XCTAssertEqual(ClusterMatching.previousOwner(of: ["A", "A", "A", "B"]), "A")
    }

    func test_newMembersAreIgnored() {
        // 새 사진 8장 + 원래 A였던 2장 → A
        XCTAssertEqual(ClusterMatching.previousOwner(of: Array(repeating: nil, count: 8) + ["A", "A"]), "A")
    }

    func test_allNew_returnsNil() {
        XCTAssertNil(ClusterMatching.previousOwner(of: [String?](repeating: nil, count: 3)))
    }

    func test_tie_returnsNil() {
        XCTAssertNil(ClusterMatching.previousOwner(of: ["A", "A", "B", "B"]))
    }

    func test_pluralityWithoutMajority_returnsNil() {
        XCTAssertNil(ClusterMatching.previousOwner(of: ["A", "A", "B", "C"]))
    }
}
