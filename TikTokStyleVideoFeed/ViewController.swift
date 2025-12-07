//
//  ViewController.swift
//  TikTokStyleVideoFeed
//
//  Created by Emirhan İpek on 7.12.2025.
//

import UIKit
import Combine

@MainActor
class ViewController: UIViewController {
    
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, Item>!
    private var itemPublisher: PassthroughSubject<[Item], Never> = PassthroughSubject()
    private var cancellables: Set<AnyCancellable> = []
    
    override func viewDidLoad() {
        super.viewDidLoad()
        self.setupCollectionView()
        self.setupDataSource()
        self.bindState()
        self.loadDataFromJSON()
    }
    
    private func createLayout() -> UICollectionViewLayout {
        let layout = UICollectionViewCompositionalLayout { (sectionIndex: Int, layoutEnvironment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection? in
            
            // Item size - full screen
            let itemSize = NSCollectionLayoutSize(
                widthDimension: .fractionalWidth(1.0),
                heightDimension: .fractionalHeight(1.0)
            )
            let item = NSCollectionLayoutItem(layoutSize: itemSize)
            
            // Group size - full screen
            let groupSize = NSCollectionLayoutSize(
                widthDimension: .fractionalWidth(1.0),
                heightDimension: .fractionalHeight(1.0)
            )
            let group = NSCollectionLayoutGroup.horizontal(layoutSize: groupSize, subitems: [item])
            
            // Section
            let section = NSCollectionLayoutSection(group: group)
            section.orthogonalScrollingBehavior = .none
            
            return section
        }
        
        return layout
    }
    
    private func setupCollectionView() {
        collectionView = UICollectionView(frame: view.bounds, collectionViewLayout: createLayout())
        collectionView.showsVerticalScrollIndicator = false
        
        collectionView.decelerationRate = .fast // We want your cell or video or switch fast when user raise their finger
        collectionView.isPagingEnabled = true // this is necassary otherwise paging effect or one video at time feel will not come
        collectionView.contentInsetAdjustmentBehavior = .never // this is to handle the issue, where inset or first cell don't come on full screen.
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.delegate = self
        
        view.addSubview(collectionView)
        
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: self.view.topAnchor),
            collectionView.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: self.view.bottomAnchor),
        ])
        
        // Register cell
        collectionView.register(TikTokStyleCell.self, forCellWithReuseIdentifier: TikTokStyleCell.reuseIdentifier)
    }
    
    private func setupDataSource() {
        dataSource = UICollectionViewDiffableDataSource<Section, Item>(collectionView: collectionView) {
            (collectionView: UICollectionView, indexPath: IndexPath, item: Item) -> UICollectionViewCell? in
            
            guard let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: TikTokStyleCell.reuseIdentifier,
                for: indexPath
            ) as? TikTokStyleCell else {
                fatalError("Cannot create new cell")
            }
            
            cell.configure(with: item)
            return cell
        }
    }
    
    // MARK: - Data Loading Methods
    private func loadDataFromJSON() {
        guard let url = Bundle.main.url(forResource: "dummy", withExtension: "json") else {
            print("Could not find dummy.json in bundle")
            return
        }
        
        do {
            let data = try Data(contentsOf: url)
            let feedResponse = try JSONDecoder().decode(FeedResponse.self, from: data)
            self.itemPublisher.send(feedResponse.items)
        } catch {
            print("Error loading JSON: \(error)")
        }
    }
    
    // MARK: Binding for Combine
    private func bindState() {
        itemPublisher.sink { [weak self] items in
            guard let self = self else { return }
            // Reload CollectionView
            var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
            snapshot.appendSections([.main])
            snapshot.appendItems(items)
            dataSource.apply(snapshot, animatingDifferences: false)
        }.store(in: &cancellables)
    }
}

extension ViewController: UICollectionViewDelegate, UIScrollViewDelegate {
    func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        print("willDisplay")
        guard let cell = cell as? TikTokStyleCell else { return }
        cell.play()
    }
    
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        // 1
        let cells = collectionView.visibleCells
        // cell are empty no need to do anything
        // 2
        guard cells.isEmpty == false else {
            return
        }
        // 3
        guard let window = self.view.window else {
            return
        }
        // 4
        for cell in cells {
            // 5
            guard let tikTokcell = cell as? TikTokStyleCell else {
                continue
            }
            guard let superView = cell.superview else {
                continue
            }
            // 6
            let cellFrame = tikTokcell.frame
            let rect = window.convert(cellFrame, from: superView)
            // 7
            let inter = rect.intersection(window.bounds)
            // 8
            let ratio = (inter.width * inter.height) / (cellFrame.width * cellFrame.height) * 100
            // 9
            let rep = (String(Int(ratio)) + "%")
            tikTokcell.titleLabel.text = rep
            tikTokcell.subtitleLabel.text = rep
            // 10
            if ratio > 80 {
                tikTokcell.play()
            } else {
                tikTokcell.pause()
            }
        }
    }
}
