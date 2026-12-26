import '../../core/model.dart';
import '../../data/ppl_catalog.dart';

ExerciseVideo? videoFor(Json exercise) {
  final id = exercise['id'];
  final info = pplClips[id];
  if (info == null || exercise['templateId'] != pplTemplate) {
    return exerciseVideos[id];
  }
  return ExerciseVideo(
    info['youtubeVideoId'],
    info['videoTitle'],
    info['videoSource'],
    videoDuration: info['videoDuration'],
    videoLanguage: info['videoLanguage'],
    verificationStatus: 'metadata_and_embed_allowed',
  );
}

class ExerciseVideo {
  final String id, title, author;
  final String? note;
  final String? videoLanguage, alternativeVideoUrl, videoVerifiedAt;
  final int? videoDuration;
  final String verificationStatus;
  String get videoUrl => watchUrl.toString();
  String get youtubeVideoId => id;
  String get videoTitle => title;
  String get videoSource => author;
  String get videoThumbnail => 'https://i.ytimg.com/vi/$id/hqdefault.jpg';
  const ExerciseVideo(
    this.id,
    this.title,
    this.author, {
    this.note,
    this.videoLanguage,
    this.videoDuration,
    this.alternativeVideoUrl,
    this.videoVerifiedAt,
    this.verificationStatus = 'review_pending',
  });
  Uri get watchUrl => Uri.https('www.youtube.com', '/watch', {'v': id});
}

// Original publisher pages, checked 2026-11-30. These are official embeds,
// not downloaded copies or republished media. Availability remains publisher-owned.
const exerciseVideos = <String, ExerciseVideo>{
  'machine_hip_thrust': ExerciseVideo(
    'LGuI48EwHHI',
    'Insignia Series Glute Bridge',
    'Life FitnessTraining',
    note: 'مثال عام لجهاز دفع الورك بحزمة أوزان؛ قد يختلف جهاز ناديك. تعلّم ضبطه الفعلي، وغيّر أساس الحمل إن كان بالألواح.',
  ),
  'pallof': ExerciseVideo(
    'HXrLaqNIkTs',
    'How To Do A Pallof Press',
    'PureGym',
    note: 'باستخدام الكابل والمقبض الفردي؛ قاوم الدوران ولا تلف الخصر.',
  ),
  'straight_arm_pulldown': ExerciseVideo(
    'ey9Fv3FGrRg',
    'How To Do Straight Arm Lat Pulldowns',
    'PureGym',
  ),
  'db_glute_bridge': ExerciseVideo(
    'cruqsnAyU6A',
    'How To Do A Glute Bridge With A Dumbbell',
    'PureGym',
  ),
  'incline_plate_press': ExerciseVideo(
    'df8H_mSTYNg',
    'Technogym Plate Loaded Incline Chest Press Machine',
    'Ria Mestiza',
    note: 'نسخة بالألواح المضافة: لا تفترض وزن ذراع الجهاز. لا تنقل أوزانها إلى جهاز بحزمة.',
  ),
  'leg_press': ExerciseVideo(
    'p5dCqF7wWUw',
    'How To Use The Leg Press Machine',
    'PureGym',
  ),
  'leg_curl': ExerciseVideo(
    'IOufFLwNOTU',
    'Technogym Seated Leg Curl Machine',
    'Travis Tarrant',
  ),
  'leg_extension': ExerciseVideo(
    '4ZDm5EbiFI8',
    'How To Do A Leg Extension',
    'PureGym',
  ),
  'glute_bridge': ExerciseVideo(
    'tqp5XQPpTxY',
    'How To Do A Glute Bridge',
    'PureGym',
  ),
  'calf_raise': ExerciseVideo(
    'uijZ0RQK95c',
    'Heel Raises',
    'NHS University Hospitals Plymouth Physiotherapy',
    note: 'في خطتك: بوزن الجسم وعلى القدمين معًا.',
  ),
  'chest_press': ExerciseVideo(
    'CIykDiF4sfg',
    'How To Do A Seated Chest Press',
    'PureGym',
  ),
  'incline_machine': ExerciseVideo(
    'df8H_mSTYNg',
    'Technogym Plate Loaded Incline Chest Press Machine',
    'Ria Mestiza',
  ),
  'pec_deck': ExerciseVideo(
    '3RSVEKVy4Cg',
    'How to PROPERLY Use the Pec Deck',
    'Colossus Fitness',
  ),
  'pushdown': ExerciseVideo(
    'LXkCrxn3caQ',
    'How To Do A Tricep Pushdown',
    'PureGym',
  ),
  'crunch': ExerciseVideo(
    'NnVhqMQRvmM',
    'How to do an abdominal crunch',
    'PureGym',
  ),
  'lat_pulldown': ExerciseVideo(
    'JGeRYIZdojU',
    'How To Do A Lat Pulldown',
    'PureGym',
  ),
  'row': ExerciseVideo(
    'lJoozxC0Rns',
    'How To Do A Seated Cable Row',
    'PureGym',
  ),
  'hammer': ExerciseVideo('B4RznoFvTl4', 'How To Do Hammer Curls', 'PureGym'),
  'wrist_flex': ExerciseVideo(
    'S-ynXc4M-mY',
    'Wrist Curl Quick How-to',
    'MuscleWiki',
  ),
  'wrist_extend': ExerciseVideo(
    'lyMpCIUE6ms',
    'Dumbbell Wrist Extension Quick How-to',
    'MuscleWiki',
    note: 'اسند الساعدين، وحرّك الرسغين بمدى صغير كما في وصف خطتك.',
  ),
  'shoulder_press': ExerciseVideo(
    'GcY6TZxfS0k',
    'How To Use The Shoulder Press Machine',
    'PureGym',
  ),
  'lateral_raise': ExerciseVideo(
    'z-kOn7flIZg',
    'How To Do Lateral Raises',
    'PureGym',
  ),
  'reverse_pec': ExerciseVideo(
    '4V5dAIui73Y',
    'Reverse Fly Machine Demonstration',
    'THE HUNGRY ELITE',
  ),
  'dead_bug': ExerciseVideo('9RK9UUgKIQE', 'Deadbugs', 'PureGym'),
  'side_plank': ExerciseVideo(
    'skgAWZ6CUYw',
    'Modified Side Plank',
    'BSR Physical Therapy',
    note: 'النسخة المعدلة من الركبتين؛ سجّل زمن كل جهة حسب خطتك.',
  ),
  'incline_db': ExerciseVideo(
    'oZVCBM9f8Eo',
    'How To Do A Dumbbell Incline Press',
    'PureGym',
  ),
  'flat_db': ExerciseVideo(
    'AduT4Eq-iP0',
    'How To Do A Dumbbell Bench Press',
    'PureGym',
  ),
  'front_plank': ExerciseVideo('q4rDeHYMcIg', 'How To Do A Plank', 'PureGym'),
};

const videoAppOrigin = 'https://com.yaser.tamareeni';

String youtubeDocument(ExerciseVideo video) {
  if (!RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(video.id)) {
    throw const FormatException('معرف فيديو غير صالح');
  }
  // The reverse-DNS app ID supplies the identity Google requires for WebViews.
  // https://developers.google.com/youtube/terms/required-minimum-functionality
  return '''<!doctype html><html lang="ar"><head>
<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
<meta name="referrer" content="strict-origin-when-cross-origin">
<style>html,body,#player{margin:0;width:100%;height:100%;background:#000;overflow:hidden}</style>
</head><body><div id="player"></div><script>
var player;
function report(event,code){TamareeniVideo.postMessage(JSON.stringify({event:event,code:code}));}
function onYouTubeIframeAPIReady(){
 player=new YT.Player('player',{
  host:'https://www.youtube-nocookie.com',videoId:'${video.id}',width:'100%',height:'100%',
  playerVars:{autoplay:0,playsinline:1,controls:1,fs:1,rel:0,hl:'ar',cc_load_policy:1,cc_lang_pref:'ar',origin:'$videoAppOrigin',widget_referrer:'$videoAppOrigin'},
  events:{onReady:function(){report('ready',0);},onStateChange:function(e){report('state',e.data);},onError:function(e){report('error',e.data);}}
 });
}
var tag=document.createElement('script');tag.src='https://www.youtube.com/iframe_api';
tag.onerror=function(){report('error',-1);};document.head.appendChild(tag);
</script></body></html>''';
}
