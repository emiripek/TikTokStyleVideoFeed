//
//  PlayerView.swift
//  TikTokStyleVideoFeed
//
//  Created by Emirhan İpek on 7.12.2025.
//

import UIKit
import AVFoundation
import Combine

class PlayerView: UIView {
    
    private var playerLayer: AVPlayerLayer?
    private var player: AVPlayer?
    // ADDED: Store reference to player item for notifications
    private var playerItem: AVPlayerItem?
    private var subscriptions = Set<AnyCancellable>()
    // ADDED: Control looping behavior
    private var isLooping: Bool = true
    
    // ADDED: Add if you want to do something at the end of the video
    public var onVideoFinished: (() -> Void)?
    // ADDED: Add if you want full screen size videos
    private var videoGravity: AVLayerVideoGravity = .resizeAspectFill
    
    override func layoutSubviews() {
        super.layoutSubviews()
        self.playerLayer?.frame = bounds
    }
    
    func playMedia(at url: URL) {
        // make an av asset from url
        let asset = AVURLAsset(url: url)
        let playerItem = AVPlayerItem(asset: asset)
        
        // setup player layer
        let playerLayer = AVPlayerLayer()
        self.layer.addSublayer(playerLayer)
        playerLayer.frame = bounds
        self.playerLayer = playerLayer
        playerLayer.videoGravity = videoGravity
        
        // setup AVPlayer
        let player = AVQueuePlayer(playerItem: playerItem)
        player.isMuted = true
        // ADDED: Most important line if you want to play video on loop, miss it you won't know why it's not working.
        player.actionAtItemEnd = isLooping ? .none : .pause
        self.player = player
        
        // Assign to player to player layer to display
        self.playerLayer?.player = player
        // ADDED: Store player item reference for notifications
        self.playerItem = playerItem
        
        // MODIFIED: Extracted publisher binding to separate function
        self.bindPublishers()
        
        // Set the item as the player's current item.
        self.player?.replaceCurrentItem(with: playerItem)
    }
    
    // ADDED: New function to handle all publisher bindings
    private func bindPublishers() {
        self.playerItem?.publisher(for: \.status)
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self else { return }
                switch status {
                case .readyToPlay:
                    // Ready to play. Present playback UI.
                    self.player?.play()
                case .failed: break
                    // A failure while loading media occurred.
                default:
                    break
                }
            }
            .store(in: &subscriptions)
        
        // ADDED: Observe when video ends to loop it
        NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime, object: playerItem)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                print("Video ended, looping...")
                // Seek to beginning and play again
                if self.isLooping == true {
                    self.player?.seek(to: .zero)
                    self.player?.play()
                } else {
                    self.onVideoFinished?()
                }
            }
            .store(in: &subscriptions)
    }
    
    func play() {
        self.player?.play()
    }
    func pause() {
        self.player?.pause()
    }
}
