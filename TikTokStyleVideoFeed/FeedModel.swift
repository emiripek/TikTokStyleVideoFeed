//
//  FeedModel.swift
//  TikTokStyleVideoFeed
//
//  Created by Emirhan İpek on 7.12.2025.
//

import Foundation

// MARK: - JSON Response wrapper
struct FeedResponse: Codable, Sendable {
    let items: [Item]
}

struct Item: Hashable, Codable, Sendable {
    let id: Int
    let title: String
    let subtitle: String
    let colourName: String
    let videoUrl: String
}

// MARK: - Data Models
enum Section: Hashable, Sendable {
    case main
}
