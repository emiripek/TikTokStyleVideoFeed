//
//  PlayerView.swift
//  TikTokStyleVideoFeed
//
//  Created by Emirhan İpek on 7.12.2025.
//

import UIKit
import AVFoundation
import Combine

enum VideoState {
    case stopped
    case playing
    case paused
    case buffering
}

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
    
    // MARK: - UI Components
    private lazy var activityIndicator: UIActivityIndicatorView = {
        let indicator = UIActivityIndicatorView(style: .large)
        indicator.translatesAutoresizingMaskIntoConstraints = false
        indicator.hidesWhenStopped = true // Automatically hides when stopped
        indicator.color = .white // Visible against dark video content
        return indicator
    }()
    
    // MARK: - State Publishers
    private var videoIsBufferOrStallPublisher: AnyPublisher<Bool, Never>?
    
    private lazy var playPauseButton: UIButton = {
        let button = UIButton(type: .custom)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.backgroundColor = UIColor.black.withAlphaComponent(0.6)
        button.layer.cornerRadius = 30
        button.tintColor = .white
        button.alpha = 0.0
        // Configure button images
        let playImage = UIImage(systemName: "play.fill")?.withConfiguration(UIImage.SymbolConfiguration(pointSize: 24, weight: .medium))
        let pauseImage = UIImage(systemName: "pause.fill")?.withConfiguration(UIImage.SymbolConfiguration(pointSize: 24, weight: .medium))
        button.setImage(playImage, for: .normal)
        button.setImage(pauseImage, for: .selected)
        button.addTarget(self, action: #selector(playPauseButtonTapped), for: .touchUpInside)
        return button
    }()
    
    private var videoStatePublisher: CurrentValueSubject<VideoState, Never> = .init(.stopped)
    
    // Auto-hide timer for play/pause button
    private var autoHideTimer: Timer?
    private let autoHideDelay: TimeInterval = 3.0
    
    // MARK: - Slider Components
    private lazy var videoSlider: UISlider = {
        let slider = UISlider()
        slider.translatesAutoresizingMaskIntoConstraints = false
        slider.minimumValue = 0.0
        slider.maximumValue = 1.0
        slider.value = 0.0
        slider.thumbTintColor = .white
        slider.minimumTrackTintColor = .red
        slider.maximumTrackTintColor = UIColor.white.withAlphaComponent(0.3)
        
        slider.addTarget(self, action: #selector(sliderBeganScrubbing), for: .touchDown)
        slider.addTarget(self, action: #selector(sliderEndedScrubbing), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        
        return slider
    }()
    
    private lazy var controlsContainerView: UIView = {
        let view = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.backgroundColor = UIColor.black.withAlphaComponent(0.3)
        view.isHidden = true  // Hidden until player is ready
        return view
    }()
    
    // Track whether user is currently scrubbing
    private var isSeekInProgress: Bool = false
    
    // MARK: - Time Observer
    private var timeObserver: Any?
    
    // MARK: - Initialization
    override init(frame: CGRect) {
        super.init(frame: frame)
        self.addCustomView()
        self.setupTapGesture()
        self.bindVideoStatePublisher()
    }
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    // MARK: - Cleanup
    deinit {
        print("PlayerView deinit called")
        cleanup()
    }
    
    // MARK: - Memory Management
    private func cleanup() {
        // Remove time observer
        removeTimeObserver()
        
        // Cancel auto-hide timer
        autoHideTimer?.invalidate()
        autoHideTimer = nil
        
        // Cancel all Combine subscriptions
        subscriptions.forEach { $0.cancel() }
        subscriptions.removeAll()
        
        // Clean up player and related objects
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        
        playerItem = nil
        
        // Remove player layer
        playerLayer?.removeFromSuperlayer()
        playerLayer = nil
        
        // Reset UI state
        videoSlider.value = 0.0
        playPauseButton.alpha = 0.0
        controlsContainerView.isHidden = true
        hideActivityIndicator()
        
        // Additional safety cleanup for CurrentValueSubject
        videoStatePublisher.send(completion: .finished)
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        self.playerLayer?.frame = bounds
    }
    
    // MARK: - UI Setup
    private func addCustomView() {
        self.addSubview(activityIndicator)
        self.addSubview(playPauseButton)
        self.addSubview(controlsContainerView)// this is new
        
        // Add slider to controls container
        controlsContainerView.addSubview(videoSlider)// this is new
        
        NSLayoutConstraint.activate([
            // Activity Indicator
            activityIndicator.centerXAnchor.constraint(equalTo: centerXAnchor),
            activityIndicator.centerYAnchor.constraint(equalTo: centerYAnchor),
            
            // Play/Pause Button
            playPauseButton.centerXAnchor.constraint(equalTo: centerXAnchor),
            playPauseButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            playPauseButton.widthAnchor.constraint(equalToConstant: 60),
            playPauseButton.heightAnchor.constraint(equalToConstant: 60),
            
            // Controls Container // this is new
            controlsContainerView.leadingAnchor.constraint(equalTo: leadingAnchor),
            controlsContainerView.trailingAnchor.constraint(equalTo: trailingAnchor),
            controlsContainerView.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor),
            controlsContainerView.heightAnchor.constraint(equalToConstant: 60),
            
            // Video Slider // this is new
            videoSlider.leadingAnchor.constraint(equalTo: controlsContainerView.leadingAnchor, constant: 16),
            videoSlider.trailingAnchor.constraint(equalTo: controlsContainerView.trailingAnchor, constant: -16),
            videoSlider.centerYAnchor.constraint(equalTo: controlsContainerView.centerYAnchor),
            videoSlider.heightAnchor.constraint(equalToConstant: 30)
        ])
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
        player.isMuted = false
        // ADDED: Most important line if you want to play video on loop, miss it you won't know why it's not working.
        player.actionAtItemEnd = isLooping ? .none : .pause
        self.player = player
        
        // Assign to player to player layer to display
        self.playerLayer?.player = player
        
        // Start monitoring playback progress
        self.addTimeObserver()
        
        // ADDED: Store player item reference for notifications
        self.playerItem = playerItem
        
        // MODIFIED: Extracted publisher binding to separate function
        self.bindPublishers()
        
        // Set the item as the player's current item.
        self.player?.replaceCurrentItem(with: playerItem)
        
        // Ensure activity indicator stays above the video layer
        self.bringSubviewToFront(activityIndicator)
        
        self.bringSubviewToFront(playPauseButton)
        
        // Make sure controls appear above the video
        self.bringSubviewToFront(controlsContainerView)
    }
    
    // ADDED: New function to handle all publisher bindings
    private func bindPublishers() {
        self.playerItem?.publisher(for: \.status)
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self = self else { return }
                switch status {
                case .readyToPlay:
                    controlsContainerView.isHidden = false  // Show controls when ready
                case .failed:
                    break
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
        
        // MARK: - Buffer State Monitoring
        // Combined buffer and stall state publisher
        videoIsBufferOrStallPublisher = self.player?.publisher(for: \.timeControlStatus)
            .map { [weak self] status in
                // Show activity indicator when waiting for buffering or network
                guard let self = self else { return false }
                switch status {
                case .waitingToPlayAtSpecifiedRate:
                    // Player is waiting (buffering)
                    self.videoStatePublisher.value = .buffering
                    return true
                case .playing:
                    // Player is actively playing
                    self.videoStatePublisher.value = .playing
                    return false
                case .paused:
                    // Player is paused (only set if not buffering)
                    if self.videoStatePublisher.value != .buffering {
                        self.videoStatePublisher.value = .paused
                    }
                    return false
                @unknown default:
                    return false
                }
            }
            .removeDuplicates()
            .eraseToAnyPublisher()
        // Subscribe to buffer state changes
        videoIsBufferOrStallPublisher?
            .receive(on: DispatchQueue.main) // Update UI on main thread
            .sink { [weak self] shouldShowIndicator in
                guard let self else { return }
                if shouldShowIndicator {
                    self.showActivityIndicator()
                } else {
                    self.hideActivityIndicator()
                }
            }
            .store(in: &subscriptions)
    }
    
    // MARK: - Loading State Management
    private func showActivityIndicator() {
        activityIndicator.startAnimating()
        bringSubviewToFront(activityIndicator)
    }
    private func hideActivityIndicator() {
        activityIndicator.stopAnimating()
    }
    
    func play() {
        self.player?.play()
    }
    func pause() {
        self.player?.pause()
    }
    
    @objc
    private func playPauseButtonTapped() {
        togglePlayPause()
        showPlayPauseButton()
    }
    private func togglePlayPause() {
        guard let player = self.player else { return }
        let videoState: VideoState = self.videoStatePublisher.value
        if videoState == .playing {
            player.pause()
        } else if videoState == .paused {
            player.play()
        }
    }
}

extension PlayerView {
    private func bindVideoStatePublisher() {
        // Subscribe to video state changes and update UI accordingly
        videoStatePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                guard let self = self else { return }
                switch state {
                case .stopped:
                    playPauseButton.isSelected = false
                case .playing:
                    playPauseButton.isSelected = true
                case .paused:
                    playPauseButton.isSelected = false
                case .buffering: break
                }
            }
            .store(in: &subscriptions)
    }
    
    private func showPlayPauseButton() {
        // Cancel existing timer
        autoHideTimer?.invalidate()
        // Show button with animation
        UIView.animate(withDuration: 0.3, animations: {
            self.playPauseButton.alpha = 1.0
            self.playPauseButton.transform = CGAffineTransform(scaleX: 1.1, y: 1.1)
        }) { _ in
            UIView.animate(withDuration: 0.1) {
                self.playPauseButton.transform = .identity
            }
        }
        // Start auto-hide timer
        autoHideTimer = Timer.scheduledTimer(withTimeInterval: autoHideDelay, repeats: false) { [weak self] _ in
            self?.hidePlayPauseButton()
        }
    }
    private func hidePlayPauseButton() {
        UIView.animate(withDuration: 0.3) {
            self.playPauseButton.alpha = 0.0
        }
        autoHideTimer?.invalidate()
        autoHideTimer = nil
    }
    
    // MARK: Private
    private func setupTapGesture() {
        let tapGesture = UITapGestureRecognizer(target: self, action: #selector(viewTapped))
        self.addGestureRecognizer(tapGesture)
    }
    @objc
    private func viewTapped() {
        togglePlayPause()
        showPlayPauseButton()
    }
}

// MARK: - Video Seek & Slider Controls
extension PlayerView {
    
    // Performs precise video seeking
    private func seekVideoSlider(to time: CMTime, completion: @escaping (Bool) -> Void) {
        guard let player = self.player else {
            completion(false)
            return
        }
        
        // Use zero tolerance for precise seeking
        player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { finished in
            DispatchQueue.main.async {
                completion(finished)
            }
        }
    }
    
    @objc
    private func sliderBeganScrubbing() {
        isSeekInProgress = true
        
        // Pause during scrubbing for smoother experience
        player?.pause()
    }
    
    @objc
    private func sliderEndedScrubbing() {
        
        guard let duration = playerItem?.duration else {
            isSeekInProgress = false
            return
        }
        
        // Convert slider value (0.0-1.0) to video time
        let durationSeconds = CMTimeGetSeconds(duration)
        let seekTime = Double(videoSlider.value) * durationSeconds
        let cmSeekTime = CMTimeMakeWithSeconds(seekTime, preferredTimescale: duration.timescale)
        
        // Perform the seek operation
        seekVideoSlider(to: cmSeekTime) { [weak self] finished in
            guard let self = self else { return }
            
            self.isSeekInProgress = false
            
            if finished {
                // Resume playback after successful seek
                self.player?.play()
            } else {
            }
        }
    }
    
    // MARK: - Time Observation
    private func addTimeObserver() {
        guard let player = self.player else { return }
        
        // Update every 0.1 seconds for smooth progress
        let timeInterval = CMTimeMakeWithSeconds(0.1, preferredTimescale: CMTimeScale(NSEC_PER_SEC))
        
        timeObserver = player.addPeriodicTimeObserver(forInterval: timeInterval, queue: .main) { [weak self] time in
            self?.updateSliderProgress(with: time)
        }
    }
    
    private func removeTimeObserver() {
        guard let timeObserver = timeObserver, let player = self.player else { return }
        
        player.removeTimeObserver(timeObserver)
        self.timeObserver = nil
    }
    private func updateSliderProgress(with time: CMTime) {
        // Don't interfere with user scrubbing
        guard !isSeekInProgress else { return }
        
        guard let duration = playerItem?.duration, duration.seconds > 0 else { return }
        
        // Calculate progress as percentage
        let currentSeconds = CMTimeGetSeconds(time)
        let durationSeconds = CMTimeGetSeconds(duration)
        
        // Update slider position
        videoSlider.value = Float(currentSeconds / durationSeconds)
    }
}
