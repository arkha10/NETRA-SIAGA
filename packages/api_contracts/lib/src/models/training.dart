/// Training curriculum models (mirrors `/training/...`).

class TrainingModule {
  const TrainingModule({
    required this.id,
    required this.title,
    required this.objective,
    this.hazardContext,
    this.prerequisites = const <String>[],
    this.estimatedMinutes = 10,
    this.steps = const <TrainingStep>[],
    this.source,
    this.reviewer,
    this.version = '1',
    this.supervisionLabel,
  });

  final String id;
  final String title;
  final String objective;
  final String? hazardContext;
  final List<String> prerequisites;
  final int estimatedMinutes;
  final List<TrainingStep> steps;
  final String? source;
  final String? reviewer;
  final String version;

  /// e.g. "Field exercise terawasi" / "Indoor/demonstrasi".
  final String? supervisionLabel;

  factory TrainingModule.fromJson(Map<String, dynamic> json) {
    return TrainingModule(
      id: json['id'] as String,
      title: json['title'] as String,
      objective: json['objective'] as String,
      hazardContext: json['hazard_context'] as String?,
      prerequisites:
          (json['prerequisites'] as List<dynamic>? ?? const <dynamic>[])
              .cast<String>(),
      estimatedMinutes:
          (json['estimated_minutes'] as num?)?.toInt() ?? 10,
      steps: (json['steps'] as List<dynamic>? ?? const <dynamic>[])
          .map((e) => TrainingStep.fromJson(e as Map<String, dynamic>))
          .toList(),
      source: json['source'] as String?,
      reviewer: json['reviewer'] as String?,
      version: (json['version'] as String?) ?? '1',
      supervisionLabel: json['supervision_label'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'title': title,
      'objective': objective,
      'hazard_context': hazardContext,
      'prerequisites': prerequisites,
      'estimated_minutes': estimatedMinutes,
      'steps': steps.map((s) => s.toJson()).toList(),
      'source': source,
      'reviewer': reviewer,
      'version': version,
      'supervision_label': supervisionLabel,
    };
  }
}

class TrainingStep {
  const TrainingStep({
    required this.order,
    required this.instruction,
    this.expectedAction,
    this.supervisionNote,
    this.audioDemoAsset,
  });

  final int order;
  final String instruction;
  final String? expectedAction;
  final String? supervisionNote;
  final String? audioDemoAsset;

  factory TrainingStep.fromJson(Map<String, dynamic> json) {
    return TrainingStep(
      order: (json['order'] as num).toInt(),
      instruction: json['instruction'] as String,
      expectedAction: json['expected_action'] as String?,
      supervisionNote: json['supervision_note'] as String?,
      audioDemoAsset: json['audio_demo_asset'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'order': order,
      'instruction': instruction,
      'expected_action': expectedAction,
      'supervision_note': supervisionNote,
      'audio_demo_asset': audioDemoAsset,
    };
  }
}

/// Assessment outcome for a single step (PRD §9.3).
enum StepOutcome {
  independent,
  verbalPrompt,
  physicalGuidance,
  notYetMastered,
  notAssessed;

  static StepOutcome fromWire(String? value) {
    switch (value) {
      case 'independent':
        return StepOutcome.independent;
      case 'verbal_prompt':
        return StepOutcome.verbalPrompt;
      case 'physical_guidance':
        return StepOutcome.physicalGuidance;
      case 'not_yet_mastered':
        return StepOutcome.notYetMastered;
      case 'not_assessed':
        return StepOutcome.notAssessed;
      default:
        return StepOutcome.notAssessed;
    }
  }

  String toWire() {
    switch (this) {
      case StepOutcome.independent:
        return 'independent';
      case StepOutcome.verbalPrompt:
        return 'verbal_prompt';
      case StepOutcome.physicalGuidance:
        return 'physical_guidance';
      case StepOutcome.notYetMastered:
        return 'not_yet_mastered';
      case StepOutcome.notAssessed:
        return 'not_assessed';
    }
  }

  String get label {
    switch (this) {
      case StepOutcome.independent:
        return 'mandiri tanpa arahan';
      case StepOutcome.verbalPrompt:
        return 'dengan satu arahan lisan';
      case StepOutcome.physicalGuidance:
        return 'membutuhkan bantuan fisik';
      case StepOutcome.notYetMastered:
        return 'belum dikuasai';
      case StepOutcome.notAssessed:
        return 'belum dinilai';
    }
  }
}

class TrainingSession {
  const TrainingSession({
    required this.id,
    required this.moduleId,
    required this.startedAt,
    this.completedAt,
    this.assessments = const <StepAssessment>[],
    this.synced = false,
  });

  final String id;
  final String moduleId;
  final DateTime startedAt;
  final DateTime? completedAt;
  final List<StepAssessment> assessments;
  final bool synced;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'module_id': moduleId,
      'started_at': startedAt.toIso8601String(),
      'completed_at': completedAt?.toIso8601String(),
      'assessments': assessments.map((a) => a.toJson()).toList(),
      'synced': synced,
    };
  }
}

class StepAssessment {
  const StepAssessment({
    required this.stepOrder,
    required this.outcome,
    this.assessor,
    this.assessedAt,
    this.note,
  });

  final int stepOrder;
  final StepOutcome outcome;
  final String? assessor;
  final DateTime? assessedAt;
  final String? note;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'step_order': stepOrder,
      'outcome': outcome.toWire(),
      'assessor': assessor,
      'assessed_at': assessedAt?.toIso8601String(),
      'note': note,
    };
  }
}
