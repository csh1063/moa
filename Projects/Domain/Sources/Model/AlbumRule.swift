//
//  AlbumRule.swift
//  Domain
//
//  Created by sanghyeon on 5/26/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

struct LabelFilter: Decodable {
    let name: String
    let min: Float?
    let max: Float?
}

public struct AlbumRule: Decodable {
    let type: String
    let minConfidence: Float
    let matchTags: [String]
    let mustHaveOneOf: [String]?
    let labelFilters: [LabelFilter]?

    enum CodingKeys: String, CodingKey {
        case type
        case minConfidence = "min_confidence"
        case matchTags = "match_tags"
        case mustHaveOneOf = "must_have_one_of"
        case labelFilters = "label_filters"
    }
}

/// 컬렉션 규칙 판단에 쓰이는 라벨만 DB에서 읽기 위한 조건
/// 이름이 names에 없거나 점수가 minConfidence 미만인 라벨은 있어도 없어도(0점) 모든 규칙의 결과가 같다
/// — min_confidence 미만이면 유효 태그가 아니고, 필터 경계(min/max)보다 낮으면 없을 때와 똑같이 통과·탈락한다
public struct RuleLabelScope {
    public let names: [String]
    public let minConfidence: Float

    init(rules: some Collection<AlbumRule>) {
        var names = Set<String>()
        var bounds: [Float] = []
        for rule in rules {
            names.formUnion(rule.matchTags)
            names.formUnion(rule.mustHaveOneOf ?? [])
            bounds.append(rule.minConfidence)
            for filter in rule.labelFilters ?? [] {
                names.insert(filter.name)
                bounds.append(contentsOf: [filter.min, filter.max].compactMap { $0 })
            }
        }
        self.names = Array(names)
        self.minConfidence = bounds.min() ?? 0
    }
}
