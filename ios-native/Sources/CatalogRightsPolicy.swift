import Foundation

enum CatalogRightsPolicy {
    static func approvedSnapshot(_ snapshot: CatalogSnapshot) -> CatalogSnapshot {
        let episodes = snapshot.episodes.filter {
            $0.status == "published" && DistributionPolicy.hasApprovedRights($0.rights_status)
        }
        let eligibleSeasonIDs = Set(episodes.map(\.season_id))
        let seasons = snapshot.seasons.filter { eligibleSeasonIDs.contains($0.id) }
        let eligibleSeriesIDs = Set(seasons.map(\.series_id))

        return CatalogSnapshot(
            movies: snapshot.movies.filter {
                $0.status == "published" && DistributionPolicy.hasApprovedRights($0.rights_status)
            },
            series: snapshot.series.filter {
                $0.status == "published" && eligibleSeriesIDs.contains($0.id)
            },
            channels: snapshot.channels.filter {
                $0.status == "published" && DistributionPolicy.hasApprovedRights($0.rights_status)
            },
            seasons: seasons,
            episodes: episodes,
            programs: snapshot.programs,
            programsError: snapshot.programsError
        )
    }
}
