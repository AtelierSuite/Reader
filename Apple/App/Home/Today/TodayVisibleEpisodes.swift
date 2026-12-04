import Hanami

struct TodayVisibleEpisodes: Equatable {
    var podcasts: [Article] = []
    var videos: [Article] = []
}
