/// A hub-installed skill whose recorded source has a newer version.
class SkillHubUpdate {
  const SkillHubUpdate({
    required this.name,
    this.identifier = '',
    this.source = '',
  });

  final String name;
  final String identifier;
  final String source;
}
