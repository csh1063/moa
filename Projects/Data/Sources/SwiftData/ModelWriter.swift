//
//  ModelWriter.swift
//  Data
//
//  Created by sanghyeon on 12/24/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import Foundation
import SwiftData

/// SwiftData 쓰기를 한 줄로 세운다.
///
/// 먼저 읽어 둔 ModelContext가 저장하면, 그 사이 다른 컨텍스트가 바꾼 칸까지 읽어 둔 옛 값으로 덮어쓴다
/// (12/24 Mac 재현 — 앨범 넣기가 사진을 읽어 둔 사이 라벨 저장이 찍은 analyzedAt이 사라졌다. 바꾼 칸만 쓰지 않는다).
/// 그래서 쓰기는 컨텍스트 만들기 → 읽기 → 바꾸기 → 저장을 이 안에서 한 번에 끝낸다.
/// - 오래 걸리는 계산(묶기·특징 추출)은 밖에서 하고, 안에서는 새로 읽어 결과만 반영한다 — 메인 스레드의 쓰기가 오래 기다리지 않게
/// - 안에서 await 하지 않는다(잠금을 잡은 채 스레드가 바뀌면 안 된다)
/// - 안에서 다른 쓰기 함수를 부르지 않는다 — 잠금은 겹쳐 잡혀도 멈추지 않지만, 바깥 컨텍스트가 안쪽 저장을 다시 덮어쓴다
enum ModelWriter {
    private static let lock = NSRecursiveLock()

    static func write<T>(_ container: ModelContainer, _ body: (ModelContext) throws -> T) rethrows -> T {
        try exclusive { try body(ModelContext(container)) }
    }

    /// 컨텍스트 없이 DB 파일을 직접 건드리는 작업(raw SQL 정리·VACUUM)이나, 컨텍스트를 직접 만들어 여러 번 저장하는 긴 작업(초기화)용
    static func exclusive<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }
}
