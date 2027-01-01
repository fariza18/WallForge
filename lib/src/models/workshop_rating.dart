class WorkshopRating {
  const WorkshopRating({
    required this.score,
    required this.votesUp,
    required this.votesDown,
    required this.subscriptions,
    required this.favorited,
    required this.views,
  });

  factory WorkshopRating.fromMap(Map map) => WorkshopRating(
    score: (map['score'] as num?)?.toDouble() ?? 0,
    votesUp: (map['votesUp'] as num?)?.toInt() ?? 0,
    votesDown: (map['votesDown'] as num?)?.toInt() ?? 0,
    subscriptions: (map['subscriptions'] as num?)?.toInt() ?? 0,
    favorited: (map['favorited'] as num?)?.toInt() ?? 0,
    views: (map['views'] as num?)?.toInt() ?? 0,
  );

  /// Steam 的 `vote_data.score`，范围 0–1。
  final double score;
  final int votesUp, votesDown, subscriptions, favorited, views;

  int get votes => votesUp + votesDown;
  double get stars => score.clamp(0.0, 1.0) * 5;

  /// 用于展示的星级（四舍五入到半星）。
  double get roundedStars => (stars * 2).round() / 2;
}
