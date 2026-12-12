# SF Symbol → Lucide 매핑 (작업 2)

| SF Symbol | Lucide | 사용처 |
|---|---|---|
| circle.fill / circle | circle | 선택 토글, NaviBarButton |
| sparkle / sparkles | sparkle / sparkles | 분석 배지, 분석시작, 설정 |
| checkmark | check | 체크리스트, 선택, 완료 |
| xmark | x | 닫기 버튼들 |
| trash | trash-2 | 삭제, 정리완료 |
| photo.on.rectangle(.angled) | images | 라이브러리 그리드셀, 대표사진변경 |
| chevron.right / chevron.forward | chevron-right | 리스트 row 화살표 |
| chevron.down | chevron-down | 섹션 접기 |
| checkmark.circle.fill | circle-check | 선택됨 표시 |
| map | map | 위치 앨범 |
| mappin / mappin.and.ellipse | map-pin | 핀, 위치 분석 |
| person.fill | user | 얼굴 앨범 |
| person.2.fill / person.2 | users | 여행자 관리, 개인정보처리방침 |
| person.2.crop.square.stack | users | 앨범 합치기 |
| person.crop.circle | circle-user | 체크리스트 인물 |
| person.fill.xmark | user-x | 여행자 제외 |
| tray.and.arrow.down.fill | inbox | 라이브러리 앨범 가져오기 |
| tray.full.fill | archive | 라이브러리 앨범 선택됨 |
| square.stack.3d.up.fill | layers | 빈상태, 분석배지, 체크리스트 |
| square.and.arrow.down | download | 사진첩 앨범 불러오기 |
| square.on.square | copy | 비슷한 사진 |
| square.on.square.dashed | split | 앨범 분리 |
| square.grid.2x2.fill | grid-2x2 | 카테고리 체크리스트 |
| airplane | plane | 여행 앨범 |
| pawprint.fill | paw-print | 동물 앨범 |
| play.fill / pause.fill | play / pause | 비디오 뷰어 |
| video.fill | video | 비디오 셀, 카테고리 |
| location.slash / location.fill | map-pin-off / map-pin | 위치 토글 |
| pencil / pencil.line | pencil / pencil-line | 편집, 앨범명 변경 |
| arrow.triangle.merge | merge | 여행 합치기 |
| fork.knife | utensils | 음식 카테고리 |
| leaf.fill | leaf | 자연 카테고리 |
| building.2.fill | building-2 | 공간/인테리어 카테고리 |
| star.fill | star | 즐겨찾기 카테고리 |
| doc.text(.fill) | file-text | 문서 카테고리, 이용약관 |
| figure.run | activity | 운동 카테고리 |
| car.fill | car | 이동 카테고리 |
| photo.fill | image | 기타 카테고리 |
| photo.badge.plus | image-plus | 사진 추가 |
| calendar | calendar | 날짜 체크리스트 |
| suitcase.fill | briefcase | 여행 체크리스트 |
| lasso.badge.sparkles | wand-sparkles | 미분석 사진 수 |
| clock.arrow.circlepath | history | 최근 분석 |
| cylinder.split.1x2 | database | 분석 용량 |
| arrow.clockwise | rotate-cw | 자동 앨범 재생성 |
| eraser | eraser | 분석 정보 삭제 |
| photo.badge.checkmark | camera | 사진 접근 범위 |

49개 SVG 다운로드 완료: `/private/tmp/claude-501/.../scratchpad/lucide_icons/*.svg`
출처: unpkg.com/lucide-static (공식 CDN), ISC 라이선스

## 12/12 추가 (라이브 포토·연사)
| 용도 | Lucide | 에셋 |
|---|---|---|
| 라이브 포토 표시 | target | lucide_target |
| 연사 표시 | layers를 시계방향 90° 회전(직접 수정, `<g transform="rotate(90 12 12)">`) | lucide_layers_horizontal |

## 12/12 변경 (앨범 아이콘 겹침 정리)
| 용도 | 이전 | Lucide | 에셋 |
|---|---|---|---|
| 앨범 탭·빈 화면·분석 진행 행 | layers | book-image | lucide_book_image |
| 카테고리 사람 | (기본 image) | user-round | lucide_user_round |
| 카테고리 여행 | (기본 image) | tickets | lucide_tickets |
| 카테고리 자연 | leaf | trees | lucide_trees |
| 카테고리 음식 | utensils | bowl-chopsticks | lucide_bowl_chopsticks |
| 카테고리 동물 | paw-print | paw-print | lucide_paw_print |
| 카테고리 특별한 날 | star | party-popper | lucide_party_popper |
| 카테고리 공간 | building-2 | armchair | lucide_armchair |
| 카테고리 문서와 쿠폰 | file-text | square-dashed-text | lucide_square_dashed_text |

안 쓰게 돼서 삭제: layers, utensils, leaf, building-2, star, activity, car
