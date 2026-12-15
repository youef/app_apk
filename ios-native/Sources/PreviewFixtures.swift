import Foundation

enum PreviewFixtures {
    static let featuredMovie = CatalogItem(
        id: "preview-featured",
        title_ar: "ليلة في العز",
        poster_url: nil,
        backdrop_url: nil,
        description: "حكاية مشوقة لعشاق السينما العربية.",
        stream_url: nil,
        quality: "HD",
        release_year: 2026,
        playback_mode: nil,
        link_health_status: nil,
        status: "published",
        featured: true,
        genre_tags: ["دراما"],
        auto_tags: nil,
        duration_minutes: 110,
        display_order: 1,
        is_kids: false,
        created_at: "2026-01-01",
        rights_status: "approved"
    )

    static let liveChannel = CatalogItem(
        id: "preview-channel",
        title_ar: "قناة العز",
        poster_url: nil,
        backdrop_url: nil,
        description: "قناة تجريبية لمعاينة واجهة البث.",
        stream_url: "https://example.com/preview.m3u8",
        quality: "HD",
        release_year: nil,
        playback_mode: "hls",
        link_health_status: "healthy",
        status: "published",
        featured: true,
        genre_tags: ["عربي"],
        auto_tags: nil,
        duration_minutes: nil,
        display_order: 1,
        is_kids: false,
        created_at: nil,
        rights_status: "approved"
    )
}
