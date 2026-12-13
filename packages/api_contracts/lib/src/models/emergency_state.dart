/// Explicit state machine for an emergency request (SOS).
///
/// Mirror of the backend dispatch state machine (PRD §8.3). The UI must
/// render these states verbatim and never invent transitions.
enum EmergencyState {
  draft,
  sending,
  open,
  accepted,
  enRoute,
  arrived,
  completed,
  cancelled,
  expired,
  failed,
  escalated,
  offlinePending;

  static EmergencyState fromWire(String? value) {
    switch (value) {
      case 'draft':
        return EmergencyState.draft;
      case 'sending':
        return EmergencyState.sending;
      case 'open':
        return EmergencyState.open;
      case 'accepted':
        return EmergencyState.accepted;
      case 'en_route':
        return EmergencyState.enRoute;
      case 'arrived':
        return EmergencyState.arrived;
      case 'completed':
        return EmergencyState.completed;
      case 'cancelled':
        return EmergencyState.cancelled;
      case 'expired':
        return EmergencyState.expired;
      case 'failed':
        return EmergencyState.failed;
      case 'escalated':
        return EmergencyState.escalated;
      case 'offline_pending':
        return EmergencyState.offlinePending;
      default:
        throw ArgumentError('Unknown emergency state: $value');
    }
  }

  String toWire() {
    switch (this) {
      case EmergencyState.draft:
        return 'draft';
      case EmergencyState.sending:
        return 'sending';
      case EmergencyState.open:
        return 'open';
      case EmergencyState.accepted:
        return 'accepted';
      case EmergencyState.enRoute:
        return 'en_route';
      case EmergencyState.arrived:
        return 'arrived';
      case EmergencyState.completed:
        return 'completed';
      case EmergencyState.cancelled:
        return 'cancelled';
      case EmergencyState.expired:
        return 'expired';
      case EmergencyState.failed:
        return 'failed';
      case EmergencyState.escalated:
        return 'escalated';
      case EmergencyState.offlinePending:
        return 'offline_pending';
    }
  }

  /// Human-readable status label (Bahasa Indonesia) for audio/semantics.
  String get label {
    switch (this) {
      case EmergencyState.draft:
        return 'draf';
      case EmergencyState.sending:
        return 'mengirim';
      case EmergencyState.open:
        return 'menunggu penolong';
      case EmergencyState.accepted:
        return 'penolong menerima';
      case EmergencyState.enRoute:
        return 'penolong menuju lokasi';
      case EmergencyState.arrived:
        return 'penolong telah tiba';
      case EmergencyState.completed:
        return 'bantuan selesai';
      case EmergencyState.cancelled:
        return 'dibatalkan';
      case EmergencyState.expired:
        return 'kedaluwarsa';
      case EmergencyState.failed:
        return 'gagal terkirim';
      case EmergencyState.escalated:
        return 'dieskalasikan';
      case EmergencyState.offlinePending:
        return 'belum terkirim (luring)';
    }
  }

  /// Whether this state means the request actually left the device.
  bool get isSent => this == EmergencyState.open ||
      this == EmergencyState.accepted ||
      this == EmergencyState.enRoute ||
      this == EmergencyState.arrived ||
      this == EmergencyState.completed ||
      this == EmergencyState.escalated ||
      this == EmergencyState.cancelled ||
      this == EmergencyState.expired;
}
