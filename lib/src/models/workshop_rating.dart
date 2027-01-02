class WorkshopRating {
  const WorkshopRating({
    required this.score,
    required this.votesUp,
    required this.votesDown,
    required this.subscriptions,
    required this.favorited,
    required this.views,
  });

  final double score;
  final int votesUp;
  final int votesDown;
  final int subscriptions;
  final int favorited;
  final int views;

  double get stars => (score <= 1 ? score * 5 : score).clamp(0, 5).toDouble();
  bool get hasScore => votesUp + votesDown > 0 || stars > 0;

  factory WorkshopRating.fromMap(Map map) => WorkshopRating(
    score: (map['score'] as num?)?.toDouble() ?? 0,
    votesUp: (map['votesUp'] as num?)?.toInt() ?? 0,
    votesDown: (map['votesDown'] as num?)?.toInt() ?? 0,
    subscriptions: (map['subscriptions'] as num?)?.toInt() ?? 0,
    favorited: (map['favorited'] as num?)?.toInt() ?? 0,
    views: (map['views'] as num?)?.toInt() ?? 0,
  );
}
