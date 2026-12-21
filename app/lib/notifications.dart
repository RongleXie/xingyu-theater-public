class FollowNotification {
  const FollowNotification({
    required this.dramaId,
    required this.title,
    required this.message,
  });

  final String dramaId;
  final String title;
  final String message;
}

List<FollowNotification> buildFollowNotifications(
  Iterable<({String dramaId, String title, int newEpisodes})> updates,
) => [
  for (final update in updates)
    if (update.newEpisodes > 0)
      FollowNotification(
        dramaId: update.dramaId,
        title: update.title,
        message: '更新 ' + update.newEpisodes.toString() + ' 集',
      ),
];
