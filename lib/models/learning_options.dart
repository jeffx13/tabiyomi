enum PictureReader { device, google }

class LearningOptions {
  bool tapSubtitle = false;

  bool lineButtons = false;

  bool hiddenLine = false;

  String? secondSubtitle;

  bool plainSubtitles = false;

  bool holdBubble = false;

  PictureReader? pictureReader;

  int hardWords = 0;

  bool askStory = false;

  LearningOptions();

  LearningOptions.fromJson(Map<String, dynamic> json) {
    tapSubtitle = json['tapSubtitle'] ?? tapSubtitle;
    lineButtons = json['lineButtons'] ?? lineButtons;
    hiddenLine = json['hiddenLine'] ?? hiddenLine;
    secondSubtitle = json['secondSubtitle'];
    plainSubtitles = json['plainSubtitles'] ?? plainSubtitles;
    holdBubble = json['holdBubble'] ?? holdBubble;
    pictureReader = PictureReader.values.asNameMap()[json['pictureReader']];
    hardWords = json['hardWords'] ?? hardWords;
    askStory = json['askStory'] ?? askStory;
  }

  Map<String, dynamic> toJson() => {
    'tapSubtitle': tapSubtitle,
    'lineButtons': lineButtons,
    'hiddenLine': hiddenLine,
    'secondSubtitle': secondSubtitle,
    'plainSubtitles': plainSubtitles,
    'holdBubble': holdBubble,
    'pictureReader': pictureReader?.name,
    'hardWords': hardWords,
    'askStory': askStory,
  };
}
