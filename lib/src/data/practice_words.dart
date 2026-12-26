part of '../../main.dart';

/// What a practice says about itself when the ring takes no readings.
///
/// [Activity.blurb] and [Activity.how] are written for a ring that follows
/// the heart. For one that does not, they would promise figures that never
/// come, so the same practice is described by what it does give.
const Map<String, String> _blurbsWithoutReadings = {
  'outdoorRun': 'GPS pace, route and elevation as you run.',
  'treadmill': 'Indoor walk or run, timed. Add the distance yourself if you like.',
  'trailRun': 'Climb rate, grade and descent as you go.',
  'walk': 'A gentle GPS-tracked walk with distance and route.',
  'hike': 'Altitude gain over the route, with hydration reminders.',
  'cycling': 'Speed, elevation and route.',
  'indoorCycling': 'No GPS, just the time you spin.',
  'rowing': 'Time on the erg.',
  'elliptical': 'Time and consistency.',
  'functional': 'Intervals and rest for mixed-modal work.',
  'hiit': 'Work and rest prompts, timed for you.',
  'jumpRope': 'Rounds and time.',
  'dance': 'Move how you like. Vyana keeps the time.',
  'basketball': 'Your time on court.',
  'football': 'Distance and sprint bursts if outdoors.',
  'badminton': 'Your time on court.',
  'tennis': 'Active time across sets.',
  'golf': 'Walking distance and duration over the round.',
  'swimming': 'Your time in the water.',
  'downhillSki': 'Time across your day on the mountain.',
  'crossCountrySki': 'Distance and pace on the track.',
  'snowboarding': 'Time across your day on the mountain.',
  'iceSkating': 'Time on the ice.',
  'iceHockey': 'Time across the game.',
  'padel': 'Time across the match.',
  'squash': 'A hard interval sport, timed.',
  'tableTennis': 'Time across the session.',
  'volleyball': 'Time across the match.',
  'hockey': 'Time across the match.',
  'boxing': 'Time across your rounds.',
  'surfing': 'Time in the water.',
  'kayaking': 'Distance and pace on the water.',
  'climbing': 'Time on the wall.',
  'freeWorkout': 'A generic session. Start, move, end.',
  'meditation': 'A timer with gentle attention cues.',
  'breathwork': 'A visual breath pacer with inhale–hold–exhale cues.',
  'mantra': 'Repetition with a soft bell.',
  'walkingMed': 'Slow, mindful pace with calm cues.',
  'soundBath': 'A passive session. Lie back and listen.',
  'hrvBreathing': 'A slow, even breath pacer.',
  'yogaFlow': 'A flowing sequence timed pose to pose.',
  'stretching': 'Held poses on a timer to build the flexibility habit.',
  'pilates': 'Controlled work, timed.',
  'warmup': 'Prime the body before a workout.',
  'cooldown': 'Ease down after a workout.',
  'coldPlunge': 'A timed plunge.',
  'recovery': 'A guided wind-down.',
  'nap': 'Non-sleep deep rest, with an audio guide.',
  'physio': 'Run your exercise checklist and keep track of it.',
};

const Map<String, String> _stepsWithoutReadings = {
  'Vyana tracks distance and steps in the background.':
      'Vyana tracks distance in the background.',
  'After each set, tap Log set. A rest timer starts and Vyana '
          'watches your heart rate come down.':
      'After each set, tap Log set. A rest timer starts.',
  'Vyana records heart rate and time until you end it.':
      'Vyana records the time until you end it.',
  'Tap End to bank the run — zones, gain and recovery are computed for you.':
      'Tap End to bank the run. Pace and climb are worked out for you.',
  'Finish to see rounds and your HR response.': 'Finish to see your rounds.',
};

final _aboutReadings = RegExp(
  r'\bHRV?\b|heart rate|\bheart sync|baseline reading|[Tt]ake a reading|'
  'ring snug|tracks zones|are tracked|We measure|Read again',
);

/// What a ring that measures only when asked still does not give.
final _aboutTracking = RegExp(
  r'\bHRV\b|coherence|stress|calorie|distance and steps|with steps|\bstep count',
  caseSensitive: false,
);

/// [takesReadings] without [tracksBody] is a ring that gives a heart rate and
/// no more, so only the lines about the rest are changed.
String practiceBlurb(
  Activity a, {
  required bool tracksBody,
  bool takesReadings = false,
}) {
  if (tracksBody || takesReadings && !_aboutTracking.hasMatch(a.blurb)) {
    return a.blurb;
  }
  if (a.id.startsWith('user_')) {
    return a.gps
        ? 'Your own sport, outdoors: time and route.'
        : 'Your own sport: time.';
  }
  return _blurbsWithoutReadings[a.id] ?? a.blurb;
}

/// [steps] without the ones about readings. A step that is half about them
/// ("Ride; Vyana logs HR.") keeps its first half.
List<String> practiceSteps(
  List<String> steps, {
  required bool tracksBody,
  bool takesReadings = false,
}) {
  if (tracksBody) return steps;
  return [
    for (final step in steps)
      if (takesReadings && !_aboutTracking.hasMatch(step))
        step
      else if (_stepsWithoutReadings[step] case final other?)
        other
      else if (step == kRingOffCard || !_aboutReadings.hasMatch(step))
        step
      else if (step.contains(';'))
        '${step.split(';').first}.',
  ];
}
