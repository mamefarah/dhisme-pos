import 'package:supabase_flutter/supabase_flutter.dart';

import '../i18n/app_language.dart';

String _t(String so, String en) => AppLanguage.instance.isSomali ? so : en;

/// Returns a short, friendly message for display in SnackBars, in the current
/// app language. Pass [fallback] for the context-specific default when no
/// pattern matches.
String friendlyError(Object error, {String? fallback}) {
  final otherwise = fallback ??
      _t('Wax baa khaldamay. Fadlan mar kale isku day.',
          'Something went wrong. Please try again.');
  if (error is PostgrestException) {
    final msg = error.message.toLowerCase();
    if (msg.contains('discount exceeds')) {
      return _t(
          'Dhimistu way ka badan tahay xadka doorkaaga. Yaree dhimista ama milkiilaha weydii.',
          'The discount is above your limit. Lower the discount or ask the owner.');
    }
    if (msg.contains('already being processed')) {
      return _t(
          'Iibkan weli waa la socodsiinayaa. Sug daqiiqad, kadib taabo "Mar kale isku day".',
          'This sale is still being processed. Wait a moment, then tap Retry.');
    }
    if (msg.contains('does not match the original request')) {
      return _t(
          'Isku daygii hore waa la keydiyay, laakiin iibkan waa ka duwan yahay. Ka hubi Taariikhda Iibka, kadib dooro "Bilow mar kale".',
          'The earlier attempt was saved, but this sale is different. Check Sales history, then choose Start over.');
    }
    if (msg.contains('must equal sale total')) {
      return _t(
          'Wadarta bixinadu la mid ma aha wadarta iibka. Hubi qaybaha bixinta.',
          'The payments do not add up to the sale total. Check the payment amounts.');
    }
    if (msg.contains('insufficient') ||
        msg.contains('not enough') ||
        msg.contains('stock')) {
      return _t('Kayd ku filan ma jiro si iibkan loo dhammeeyo. Hubi kaydka hadda jira.',
          'Not enough stock to complete this sale. Check current stock levels.');
    }
    if (msg.contains('already submitted') ||
        msg.contains('duplicate') && msg.contains('closing')) {
      return _t('Xiridda lacagta maanta horay ayaa loo gudbiyay.',
          'Cash closing for today has already been submitted.');
    }
    if (msg.contains('already decided') || msg.contains('not pending')) {
      return _t('Codsigan horay ayaa go\'aan looga gaaray.',
          'This request has already been decided.');
    }
    if (msg.contains('blocked from credit')) {
      return _t(
          'Macmiilkan waa laga xannibay deynta. Milkiilaha ka codso inuu furo marka hore.',
          'This customer is blocked from credit sales. Ask the owner to unblock them first.');
    }
    if (msg.contains('credit limit')) {
      return _t(
          'Xadka deynta waa la dhaafay. Yaree qadarka ama milkiilaha ka codso inuu kordhiyo xadka.',
          'Credit limit exceeded. Reduce the order amount or ask the owner to increase the limit.');
    }
    if (error.code == '23505') {
      return _t('Diiwaankan horay ayuu u jiraa. Fadlan hubi inaanu labalaab ahayn.',
          'This record already exists. Please check for duplicates.');
    }
    if (error.code == '23503') {
      return _t('Diiwaan loo baahan yahay ayaa maqan. Fadlan cusboonaysii oo mar kale isku day.',
          'A required record is missing. Please refresh and try again.');
    }
    if (error.code == '42501' ||
        msg.contains('permission denied') ||
        msg.contains('row-level security')) {
      return _t('Ogolaansho uma lihid arrintan. La xiriir milkiilaha dukaanka.',
          'You don\'t have permission to do this. Contact the store owner.');
    }
    return otherwise;
  }
  final str = error.toString().toLowerCase();
  if (str.contains('socketexception') ||
      str.contains('failed host lookup') ||
      str.contains('network is unreachable') ||
      str.contains('connection refused')) {
    return _t('Server-ka lama gaari karo. Hubi internet-kaaga.',
        'Cannot connect to the server. Check your internet connection.');
  }
  if (str.contains('timed out') ||
      str.contains('deadline exceeded') ||
      str.contains('timeout')) {
    return _t('Xiriirka waqtigiisii wuu dhammaaday. Fadlan mar kale isku day.',
        'Connection timed out. Please try again.');
  }
  return otherwise;
}

final _sqlState = RegExp(r'^[0-9A-Z]{5}$');

/// Whether a failed write may still have been committed on the server.
/// Only an error raised by PostgreSQL (a SQLSTATE) or rejected by PostgREST
/// (PGRST...) proves the transaction rolled back. postgrest-dart also throws
/// PostgrestException with the HTTP status as the code for gateway pages and
/// truncated bodies - even on 200 - and those can follow a committed sale.
/// The idempotency guard's "in flight" and "does not match" errors both mean
/// an earlier attempt with this key exists.
bool mayHaveBeenSaved(Object error) {
  if (error is! PostgrestException) return true;
  final message = error.message.toLowerCase();
  if (message.contains('already being processed') ||
      message.contains('does not match the original request')) {
    return true;
  }
  final code = error.code ?? '';
  return !(_sqlState.hasMatch(code) || code.startsWith('PGRST'));
}
