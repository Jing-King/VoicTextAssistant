/// A single voice offered by a [TtsProvider]. `id` is the provider-local
/// index used by [TtsProvider.setVoice]; `name` is the provider's own
/// identifier (e.g. "af_bella", "Microsoft Zira Desktop", "en-US-Neural2-A");
/// `language` is a BCP-47 locale tag when the provider knows it.
class TtsVoice {
  final int id;
  final String name;
  final String? language;

  const TtsVoice({
    required this.id,
    required this.name,
    this.language,
  });
}
