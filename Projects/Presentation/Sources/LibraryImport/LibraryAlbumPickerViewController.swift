//
//  LibraryAlbumPickerViewController.swift
//  Presentation
//
//  Created by sanghyeon on 9/15/26.
//  Copyright © 2026 sanghyeon. All rights reserved.
//

import UIKit
import Combine
import SnapKit
import Domain

final class LibraryAlbumPickerViewController: BaseViewController {

    /// 맨 위 "전체 가져오기" 카드와 앨범 목록 카드 — 설정 화면처럼 둥근 카드 묶음으로 보여 준다
    private enum Section: Int, CaseIterable {
        case importAll, albums
    }

    private let naviView = NaviBarView()

    private let tableView: UITableView = {
        let tableView = UITableView(frame: .zero, style: .grouped)
        tableView.separatorStyle = .none
        tableView.backgroundColor = Theme.background
        tableView.sectionHeaderTopPadding = 0
        tableView.contentInset = UIEdgeInsets(top: 12, left: 0, bottom: 40, right: 0)
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 58
        return tableView
    }()

    private let emptyLabel: UILabel = {
        let label = UILabel()
        label.text = String(localized: "가져올 수 있는 앨범이 없어요", bundle: .module)
        label.textColor = Theme.textTertiary
        label.font = .systemFont(ofSize: 15, weight: .medium)
        label.textAlignment = .center
        label.isHidden = true
        return label
    }()

    private let viewModel: LibraryAlbumPickerViewModel

    private var albums: [AlbumAsset] = []
    private var cancellables = Set<AnyCancellable>()

    override var pageTitle: String? { "사진첩 앨범 불러오기" }

    init(viewModel: LibraryAlbumPickerViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }

    required init(coder: NSCoder) {
        fatalError(Self.fatalMessage)
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        setupView()
        binding()

        viewModel.send(.appear)
    }

    private func setupView() {
        view.backgroundColor = Theme.background
        naviView.setTitle(String(localized: "사진첩 앨범 불러오기", bundle: .module))
        naviView.addButtons([LeftButton(type: .back)])

        tableView.delegate = self
        tableView.dataSource = self
        tableView.register(LibraryAlbumPickerCell.self, forCellReuseIdentifier: LibraryAlbumPickerCell.identifier)

        view.addSubview(naviView)
        view.addSubview(tableView)
        view.addSubview(emptyLabel)

        naviView.snp.makeConstraints { make in
            make.top.leading.trailing.equalToSuperview()
        }

        tableView.snp.makeConstraints { make in
            make.top.equalTo(naviView.snp.bottom)
            make.leading.trailing.bottom.equalToSuperview()
        }

        emptyLabel.snp.makeConstraints { make in
            make.center.equalTo(tableView)
            make.leading.trailing.equalToSuperview().inset(40)
        }
    }

    private func binding() {
        naviView.publisher.sink { [weak self] type in
            guard let self, type == .back else { return }
            self.viewModel.send(.dismiss)
        }
        .store(in: &cancellables)

        viewModel.transform().albums
            .receive(on: DispatchQueue.main)
            .sink { [weak self] albums in
                guard let self else { return }
                self.albums = albums
                self.emptyLabel.isHidden = !albums.isEmpty
                self.tableView.reloadData()
            }
            .store(in: &cancellables)
    }
}

extension LibraryAlbumPickerViewController: UITableViewDataSource, UITableViewDelegate {

    func numberOfSections(in tableView: UITableView) -> Int {
        Section.allCases.count
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        // 앨범이 없으면 "전체 가져오기"도 숨긴다
        guard !albums.isEmpty else { return 0 }
        return Section(rawValue: section) == .importAll ? 1 : albums.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let cell = tableView.dequeueReusableCell(
            withIdentifier: LibraryAlbumPickerCell.identifier,
            for: indexPath
        ) as? LibraryAlbumPickerCell else { return UITableViewCell() }

        if Section(rawValue: indexPath.section) == .importAll {
            cell.configureImportAll()
        } else {
            let position: CellPosition
            switch (indexPath.row, albums.count) {
            case (_, 1): position = .single
            case (0, _): position = .top
            case (albums.count - 1, _): position = .bottom
            default: position = .middle
            }
            cell.configure(with: albums[indexPath.row], position: position)
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if Section(rawValue: indexPath.section) == .importAll {
            viewModel.send(.importAll)
        } else {
            viewModel.send(.selectAlbum(albums[indexPath.row]))
        }
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        Section(rawValue: section) == .albums ? 16 : .leastNormalMagnitude
    }

    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? { UIView() }

    func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat { .leastNormalMagnitude }

    func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView? { UIView() }
}

/// 설정 화면 카드 행(MyPageCell)과 같은 모양 — 둥근 카드 묶음, 안쪽 구분선, 왼쪽 원형 아이콘
private final class LibraryAlbumPickerCell: UITableViewCell {

    static let identifier = "LibraryAlbumPickerCell"

    private let boxView: BoxView = {
        let view = BoxView()
        view.backgroundColor = Theme.surface
        return view
    }()

    private let coverView: UIView = {
        let view = UIView()
        view.layer.cornerRadius = 17
        view.layer.masksToBounds = true
        return view
    }()

    private let iconView: UIImageView = {
        let iv = UIImageView()
        iv.contentMode = .scaleAspectFit
        return iv
    }()

    private let nameLabel: UILabel = {
        let label = UILabel()
        label.font = .systemFont(ofSize: 15, weight: .medium)
        label.textColor = Theme.textPrimary
        return label
    }()

    private let countLabel: UILabel = {
        let label = UILabel()
        label.font = .systemFont(ofSize: 14, weight: .regular)
        label.textColor = Theme.textSecondary
        return label
    }()

    /// 화면 이동이 아니라 "가져오기"라서 트레이 아이콘
    private let importIcon: UIImageView = {
        let iv = UIImageView()
        iv.image = UIImage(named: "lucide_inbox", in: .module, with: nil)?.withRenderingMode(.alwaysTemplate)
        iv.contentMode = .scaleAspectFit
        return iv
    }()

    private let topSeparator = UIView(backgroundColor: Theme.strokeSoft)

    private var highlightColor = Theme.surfaceCool

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)

        backgroundColor = .clear
        selectionStyle = .none

        contentView.addSubview(boxView)
        // BoxView는 모양을 다시 그릴 때 하위 레이어를 전부 지워서 내용은 형제 뷰로 올리고 위치만 boxView에 맞춘다
        contentView.addSubview(coverView)
        coverView.addSubview(iconView)
        contentView.addSubview(nameLabel)
        contentView.addSubview(countLabel)
        contentView.addSubview(importIcon)
        contentView.addSubview(topSeparator)

        boxView.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(20)
            make.top.bottom.equalToSuperview()
        }

        coverView.snp.makeConstraints { make in
            make.size.equalTo(34)
            make.top.bottom.equalTo(boxView).inset(12)
            make.leading.equalTo(boxView).offset(14)
        }

        iconView.snp.makeConstraints { make in
            make.size.equalTo(20)
            make.center.equalToSuperview()
        }

        nameLabel.snp.makeConstraints { make in
            make.centerY.equalTo(boxView)
            make.leading.equalTo(coverView.snp.trailing).offset(12)
            make.trailing.lessThanOrEqualTo(countLabel.snp.leading).offset(-8)
        }

        countLabel.snp.makeConstraints { make in
            make.centerY.equalTo(boxView)
            make.trailing.equalTo(importIcon.snp.leading).offset(-10)
        }
        countLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        importIcon.snp.makeConstraints { make in
            make.centerY.equalTo(boxView)
            make.trailing.equalTo(boxView).offset(-14)
            make.size.equalTo(16)
        }

        topSeparator.snp.makeConstraints { make in
            make.height.equalTo(0.5)
            make.leading.equalTo(nameLabel)
            make.trailing.equalTo(boxView).offset(-14)
            make.top.equalTo(boxView)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func setHighlighted(_ highlighted: Bool, animated: Bool) {
        boxView.backgroundColor = highlighted ? highlightColor : Theme.surface
    }

    func configureImportAll() {
        apply(position: .single)
        highlightColor = Theme.surfaceWarm
        coverView.backgroundColor = Theme.surfaceWarm
        iconView.image = UIImage(named: "lucide_archive", in: .module, with: nil)?.withRenderingMode(.alwaysTemplate)
        iconView.tintColor = Theme.primary
        nameLabel.text = String(localized: "전체 가져오기", bundle: .module)
        nameLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        nameLabel.textColor = Theme.primary
        countLabel.text = nil
        importIcon.tintColor = Theme.primary
    }

    func configure(with albumAsset: AlbumAsset, position: CellPosition) {
        apply(position: position)
        highlightColor = Theme.surfaceCool
        coverView.backgroundColor = Theme.surfaceCool
        iconView.image = UIImage(named: "lucide_images", in: .module, with: nil)?.withRenderingMode(.alwaysTemplate)
        iconView.tintColor = Theme.secondary
        nameLabel.text = albumAsset.name
        nameLabel.font = .systemFont(ofSize: 15, weight: .medium)
        nameLabel.textColor = Theme.textPrimary
        countLabel.text = String(localized: "\(albumAsset.count)장", bundle: .module)
        importIcon.tintColor = Theme.textTertiary
    }

    private func apply(position: CellPosition) {
        boxView.applyStyle(position)
        topSeparator.isHidden = position == .top || position == .single
    }
}
