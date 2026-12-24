//
//  PhotoDataRepository.swift
//  Domain
//
//  Created by sanghyeon on 3/21/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import Foundation

public protocol PhotoDataRepository {
    func savePhoto(photo: Photo) throws
    func saveAllPhotosBase(_ photos: [Photo]) throws
    /// marksAnalyzed가 true일 때만 analyzedAt을 찍는다 — 주소만 저장하거나 이미지를 못 불러온 사진은 다음 분석에서 다시 라벨 분석 대상이 돼야 한다
    func saveAndUpdateLabels(photo: Photo, labels: [PhotoLabel], marksAnalyzed: Bool) async throws
    func fetchPhotos(page: Int, pageSize: Int) throws -> [Photo]
    func fetchPhotoCount() throws -> Int
    func fetchIds() throws -> [String]
    func fetchHasCoordinators() throws -> [Photo]
    /// 좌표가 있는 가장 최근 사진 하나
    func fetchLatestLocated() throws -> Photo?
    func fetchPhoto(localIdentifier: String) throws -> Photo?
    func fetchAnalyzed() throws -> [String]
    /// 주어진 id 중 분석한 사진만 — 전체를 꺼내지 않고 일부만 확인할 때
    func fetchAnalyzed(among identifiers: [String]) throws -> [String]
    /// 주어진 id 중 분석한 사진 수 — 기록을 꺼내지 않고 세기만 한다
    func fetchAnalyzedCount(among identifiers: [String]) throws -> Int
    func fetchAnalyzedCount() throws -> Int
    func fetchLocationUnanalyzed() throws -> [Photo]
    /// 앨범에 넣을 대상 — newOnly: 아직 앨범 분류를 안 거친 사진(분석하기) / false: 전체(재생성). 라벨은 카테고리만 필요해서 골라 읽는다
    /// labels: nil이면 라벨 없이, 있으면 그 조건에 맞는 라벨만 붙여서
    func fetchAlbumTargets(newOnly: Bool, labels: RuleLabelScope?, limit: Int, offset: Int) throws -> [Photo]
    /// 모든 종류의 앨범 넣기가 끝난 뒤 한 번 — 아직 분류 안 된 사진을 완료로 표시(주소 기다리는 사진 제외)
    func markAlbumTargetsGenerated() throws
    func fetchSimilarUnchecked() throws -> [Photo]
    func markSimilarChecked(identifiers: [String]) throws
    /// 여러 장을 한 번에 지운다 — 영향받는 앨범마다 한 번만 정리하고 저장한다
    func deleteBatch(identifiers: [String]) throws
    /// 날짜 범위(양끝 포함) 안의 사진 id — 위치 유무와 상관없이
    func fetchPhotoIdentifiers(from startDate: Date, to endDate: Date) throws -> [String]
    /// 시작 시각은 빼고(startDate 초과) 끝 시각까지 포함한 사진 id — 이미 있는 기간 뒤로 이어 붙일 때
    func fetchPhotoIdentifiers(after startDate: Date, through endDate: Date) throws -> [String]
}

extension PhotoDataRepository {
    func fetchPhotos(page: Int = -1, pageSize: Int = 300) throws -> [Photo] {
        return try fetchPhotos(page: page, pageSize: pageSize)
    }
}
