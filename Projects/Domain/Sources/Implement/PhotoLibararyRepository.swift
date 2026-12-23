//
//  PhotoLibraryRepository.swift
//  Domain
//
//  Created by sanghyeon on 3/11/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import Foundation
import Photos

public protocol PhotoLibraryRepository {
    func fetchPhotos(page: Int, pageCount: Int) async throws -> PhotoList
    func fetchPhotoCount() async throws -> Int
    func fetchPhotoIds() async throws -> [String]
    /// 분석 대상 사진 id — 영상 제외
    func fetchImageIds() async throws -> [String]
    /// 라이브 포토 id — DB에 저장하지 않고 앨범 만들 때 사진 앱에 조건으로 묻는다
    func fetchLivePhotoIds() async throws -> [String]
    /// 연사 묶음별 대표 사진 id
    func fetchBurstPhotoIds() async throws -> [String]
    /// 사진 id별 종류(영상·라이브·연사) — 사진 앱에 한 번에 묻는다, 사진 앱에 없는 id는 빠진다
    func fetchMediaKinds(ids: [String]) async throws -> [String: PhotoMediaKind]
    /// 연사 묶음 전체(대표 포함, 찍은 순서) — 대표 외 사진은 DB에 없어서 사진 앱에서 바로 읽는다
    func fetchBurstFrames(of id: String) async throws -> [PhotoInAlbum]
    func checkPermission() async throws -> PhotoPermission
    func loadImage<T>(id: String, type: LoadPhotoOptionType) async throws -> ImageData<T>
    /// 뷰어 재생용 — 영상만, T는 호출부에서 AVPlayerItem으로 캐스트(Domain이 AVFoundation을 몰라도 되게)
    func loadVideoAsset<T>(id: String) async throws -> T?
    /// 뷰어 재생용 — 라이브 포토만, T는 호출부에서 PHLivePhoto로 캐스트
    func loadLivePhoto<T>(id: String) async throws -> T?
    func deletePhotos(by ids: [String]) async throws
    /// 여행 앨범 "사진 추가" 피커용 — 기준 날짜 이전 사진(최신순)/이후 사진(오래된순)을 페이지 단위로 조회
    func fetchPhotos(before date: Date, page: Int, pageCount: Int) async throws -> PhotoList
    func fetchPhotos(after date: Date, page: Int, pageCount: Int) async throws -> PhotoList
    /// "사진첩 앨범 불러오기" 피커용 — 기기의 스마트 앨범 + 사용자 앨범 목록
    func fetchDeviceAlbums() async throws -> [AlbumAsset]
    /// 특정 기기 앨범에 속한 사진 전체(페이지 없이 한 번에) — 이 앨범을 moa 앨범으로 가져올 때 사용
    func fetchAllPhotos(in collection: PHAssetCollection) async throws -> [PhotoInAlbum]
    /// 썸네일 전용 — 저화질 먼저, 그다음 고화질. onImage는 1~2번 불린다
    func loadImageProgressive<T>(id: String, size: CGSize, onImage: @escaping (ImageData<T>, _ isFinal: Bool) -> Void) async
    /// 한 화면에 한꺼번에 뜰 사진들의 정보를 한 번에 미리 읽어 둔다 — 이후 이미지 로딩은 사진 앱에 따로 묻지 않는다
    func preloadAssets(ids: [String]) async
}

extension PhotoLibraryRepository {
    func fetchPhotos(page: Int = -1, pageCount: Int = 300) async throws -> PhotoList {
        try await fetchPhotos(page: page, pageCount: pageCount)
    }
}
