// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'node.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$ContactError {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ContactError);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'ContactError()';
}


}

/// @nodoc
class $ContactErrorCopyWith<$Res>  {
$ContactErrorCopyWith(ContactError _, $Res Function(ContactError) __);
}


/// Adds pattern-matching-related methods to [ContactError].
extension ContactErrorPatterns on ContactError {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( ContactError_NameTaken value)?  nameTaken,TResult Function( ContactError_NotAuthenticated value)?  notAuthenticated,TResult Function( ContactError_NotLoaded value)?  notLoaded,TResult Function( ContactError_Other value)?  other,required TResult orElse(),}){
final _that = this;
switch (_that) {
case ContactError_NameTaken() when nameTaken != null:
return nameTaken(_that);case ContactError_NotAuthenticated() when notAuthenticated != null:
return notAuthenticated(_that);case ContactError_NotLoaded() when notLoaded != null:
return notLoaded(_that);case ContactError_Other() when other != null:
return other(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( ContactError_NameTaken value)  nameTaken,required TResult Function( ContactError_NotAuthenticated value)  notAuthenticated,required TResult Function( ContactError_NotLoaded value)  notLoaded,required TResult Function( ContactError_Other value)  other,}){
final _that = this;
switch (_that) {
case ContactError_NameTaken():
return nameTaken(_that);case ContactError_NotAuthenticated():
return notAuthenticated(_that);case ContactError_NotLoaded():
return notLoaded(_that);case ContactError_Other():
return other(_that);}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( ContactError_NameTaken value)?  nameTaken,TResult? Function( ContactError_NotAuthenticated value)?  notAuthenticated,TResult? Function( ContactError_NotLoaded value)?  notLoaded,TResult? Function( ContactError_Other value)?  other,}){
final _that = this;
switch (_that) {
case ContactError_NameTaken() when nameTaken != null:
return nameTaken(_that);case ContactError_NotAuthenticated() when notAuthenticated != null:
return notAuthenticated(_that);case ContactError_NotLoaded() when notLoaded != null:
return notLoaded(_that);case ContactError_Other() when other != null:
return other(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( String existingFingerprint,  String newFingerprint)?  nameTaken,TResult Function()?  notAuthenticated,TResult Function()?  notLoaded,TResult Function( String message)?  other,required TResult orElse(),}) {final _that = this;
switch (_that) {
case ContactError_NameTaken() when nameTaken != null:
return nameTaken(_that.existingFingerprint,_that.newFingerprint);case ContactError_NotAuthenticated() when notAuthenticated != null:
return notAuthenticated();case ContactError_NotLoaded() when notLoaded != null:
return notLoaded();case ContactError_Other() when other != null:
return other(_that.message);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( String existingFingerprint,  String newFingerprint)  nameTaken,required TResult Function()  notAuthenticated,required TResult Function()  notLoaded,required TResult Function( String message)  other,}) {final _that = this;
switch (_that) {
case ContactError_NameTaken():
return nameTaken(_that.existingFingerprint,_that.newFingerprint);case ContactError_NotAuthenticated():
return notAuthenticated();case ContactError_NotLoaded():
return notLoaded();case ContactError_Other():
return other(_that.message);}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( String existingFingerprint,  String newFingerprint)?  nameTaken,TResult? Function()?  notAuthenticated,TResult? Function()?  notLoaded,TResult? Function( String message)?  other,}) {final _that = this;
switch (_that) {
case ContactError_NameTaken() when nameTaken != null:
return nameTaken(_that.existingFingerprint,_that.newFingerprint);case ContactError_NotAuthenticated() when notAuthenticated != null:
return notAuthenticated();case ContactError_NotLoaded() when notLoaded != null:
return notLoaded();case ContactError_Other() when other != null:
return other(_that.message);case _:
  return null;

}
}

}

/// @nodoc


class ContactError_NameTaken extends ContactError {
  const ContactError_NameTaken({required this.existingFingerprint, required this.newFingerprint}): super._();
  

 final  String existingFingerprint;
 final  String newFingerprint;

/// Create a copy of ContactError
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ContactError_NameTakenCopyWith<ContactError_NameTaken> get copyWith => _$ContactError_NameTakenCopyWithImpl<ContactError_NameTaken>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ContactError_NameTaken&&(identical(other.existingFingerprint, existingFingerprint) || other.existingFingerprint == existingFingerprint)&&(identical(other.newFingerprint, newFingerprint) || other.newFingerprint == newFingerprint));
}


@override
int get hashCode => Object.hash(runtimeType,existingFingerprint,newFingerprint);

@override
String toString() {
  return 'ContactError.nameTaken(existingFingerprint: $existingFingerprint, newFingerprint: $newFingerprint)';
}


}

/// @nodoc
abstract mixin class $ContactError_NameTakenCopyWith<$Res> implements $ContactErrorCopyWith<$Res> {
  factory $ContactError_NameTakenCopyWith(ContactError_NameTaken value, $Res Function(ContactError_NameTaken) _then) = _$ContactError_NameTakenCopyWithImpl;
@useResult
$Res call({
 String existingFingerprint, String newFingerprint
});




}
/// @nodoc
class _$ContactError_NameTakenCopyWithImpl<$Res>
    implements $ContactError_NameTakenCopyWith<$Res> {
  _$ContactError_NameTakenCopyWithImpl(this._self, this._then);

  final ContactError_NameTaken _self;
  final $Res Function(ContactError_NameTaken) _then;

/// Create a copy of ContactError
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? existingFingerprint = null,Object? newFingerprint = null,}) {
  return _then(ContactError_NameTaken(
existingFingerprint: null == existingFingerprint ? _self.existingFingerprint : existingFingerprint // ignore: cast_nullable_to_non_nullable
as String,newFingerprint: null == newFingerprint ? _self.newFingerprint : newFingerprint // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class ContactError_NotAuthenticated extends ContactError {
  const ContactError_NotAuthenticated(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ContactError_NotAuthenticated);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'ContactError.notAuthenticated()';
}


}




/// @nodoc


class ContactError_NotLoaded extends ContactError {
  const ContactError_NotLoaded(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ContactError_NotLoaded);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'ContactError.notLoaded()';
}


}




/// @nodoc


class ContactError_Other extends ContactError {
  const ContactError_Other({required this.message}): super._();
  

 final  String message;

/// Create a copy of ContactError
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ContactError_OtherCopyWith<ContactError_Other> get copyWith => _$ContactError_OtherCopyWithImpl<ContactError_Other>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ContactError_Other&&(identical(other.message, message) || other.message == message));
}


@override
int get hashCode => Object.hash(runtimeType,message);

@override
String toString() {
  return 'ContactError.other(message: $message)';
}


}

/// @nodoc
abstract mixin class $ContactError_OtherCopyWith<$Res> implements $ContactErrorCopyWith<$Res> {
  factory $ContactError_OtherCopyWith(ContactError_Other value, $Res Function(ContactError_Other) _then) = _$ContactError_OtherCopyWithImpl;
@useResult
$Res call({
 String message
});




}
/// @nodoc
class _$ContactError_OtherCopyWithImpl<$Res>
    implements $ContactError_OtherCopyWith<$Res> {
  _$ContactError_OtherCopyWithImpl(this._self, this._then);

  final ContactError_Other _self;
  final $Res Function(ContactError_Other) _then;

/// Create a copy of ContactError
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? message = null,}) {
  return _then(ContactError_Other(
message: null == message ? _self.message : message // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc
mixin _$LatticeEvent {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is LatticeEvent);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'LatticeEvent()';
}


}

/// @nodoc
class $LatticeEventCopyWith<$Res>  {
$LatticeEventCopyWith(LatticeEvent _, $Res Function(LatticeEvent) __);
}


/// Adds pattern-matching-related methods to [LatticeEvent].
extension LatticeEventPatterns on LatticeEvent {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( LatticeEvent_Listening value)?  listening,TResult Function( LatticeEvent_ListeningStopped value)?  listeningStopped,TResult Function( LatticeEvent_PeerConnected value)?  peerConnected,TResult Function( LatticeEvent_Resumed value)?  resumed,TResult Function( LatticeEvent_TrustChanged value)?  trustChanged,TResult Function( LatticeEvent_Reconnecting value)?  reconnecting,TResult Function( LatticeEvent_Link value)?  link,TResult Function( LatticeEvent_Message value)?  message,TResult Function( LatticeEvent_PeerDisconnected value)?  peerDisconnected,TResult Function( LatticeEvent_Error value)?  error,TResult Function( LatticeEvent_AuthFailed value)?  authFailed,TResult Function( LatticeEvent_VersionMismatch value)?  versionMismatch,TResult Function( LatticeEvent_PeerBusy value)?  peerBusy,TResult Function( LatticeEvent_BadTicket value)?  badTicket,TResult Function( LatticeEvent_Retrying value)?  retrying,required TResult orElse(),}){
final _that = this;
switch (_that) {
case LatticeEvent_Listening() when listening != null:
return listening(_that);case LatticeEvent_ListeningStopped() when listeningStopped != null:
return listeningStopped(_that);case LatticeEvent_PeerConnected() when peerConnected != null:
return peerConnected(_that);case LatticeEvent_Resumed() when resumed != null:
return resumed(_that);case LatticeEvent_TrustChanged() when trustChanged != null:
return trustChanged(_that);case LatticeEvent_Reconnecting() when reconnecting != null:
return reconnecting(_that);case LatticeEvent_Link() when link != null:
return link(_that);case LatticeEvent_Message() when message != null:
return message(_that);case LatticeEvent_PeerDisconnected() when peerDisconnected != null:
return peerDisconnected(_that);case LatticeEvent_Error() when error != null:
return error(_that);case LatticeEvent_AuthFailed() when authFailed != null:
return authFailed(_that);case LatticeEvent_VersionMismatch() when versionMismatch != null:
return versionMismatch(_that);case LatticeEvent_PeerBusy() when peerBusy != null:
return peerBusy(_that);case LatticeEvent_BadTicket() when badTicket != null:
return badTicket(_that);case LatticeEvent_Retrying() when retrying != null:
return retrying(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( LatticeEvent_Listening value)  listening,required TResult Function( LatticeEvent_ListeningStopped value)  listeningStopped,required TResult Function( LatticeEvent_PeerConnected value)  peerConnected,required TResult Function( LatticeEvent_Resumed value)  resumed,required TResult Function( LatticeEvent_TrustChanged value)  trustChanged,required TResult Function( LatticeEvent_Reconnecting value)  reconnecting,required TResult Function( LatticeEvent_Link value)  link,required TResult Function( LatticeEvent_Message value)  message,required TResult Function( LatticeEvent_PeerDisconnected value)  peerDisconnected,required TResult Function( LatticeEvent_Error value)  error,required TResult Function( LatticeEvent_AuthFailed value)  authFailed,required TResult Function( LatticeEvent_VersionMismatch value)  versionMismatch,required TResult Function( LatticeEvent_PeerBusy value)  peerBusy,required TResult Function( LatticeEvent_BadTicket value)  badTicket,required TResult Function( LatticeEvent_Retrying value)  retrying,}){
final _that = this;
switch (_that) {
case LatticeEvent_Listening():
return listening(_that);case LatticeEvent_ListeningStopped():
return listeningStopped(_that);case LatticeEvent_PeerConnected():
return peerConnected(_that);case LatticeEvent_Resumed():
return resumed(_that);case LatticeEvent_TrustChanged():
return trustChanged(_that);case LatticeEvent_Reconnecting():
return reconnecting(_that);case LatticeEvent_Link():
return link(_that);case LatticeEvent_Message():
return message(_that);case LatticeEvent_PeerDisconnected():
return peerDisconnected(_that);case LatticeEvent_Error():
return error(_that);case LatticeEvent_AuthFailed():
return authFailed(_that);case LatticeEvent_VersionMismatch():
return versionMismatch(_that);case LatticeEvent_PeerBusy():
return peerBusy(_that);case LatticeEvent_BadTicket():
return badTicket(_that);case LatticeEvent_Retrying():
return retrying(_that);}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( LatticeEvent_Listening value)?  listening,TResult? Function( LatticeEvent_ListeningStopped value)?  listeningStopped,TResult? Function( LatticeEvent_PeerConnected value)?  peerConnected,TResult? Function( LatticeEvent_Resumed value)?  resumed,TResult? Function( LatticeEvent_TrustChanged value)?  trustChanged,TResult? Function( LatticeEvent_Reconnecting value)?  reconnecting,TResult? Function( LatticeEvent_Link value)?  link,TResult? Function( LatticeEvent_Message value)?  message,TResult? Function( LatticeEvent_PeerDisconnected value)?  peerDisconnected,TResult? Function( LatticeEvent_Error value)?  error,TResult? Function( LatticeEvent_AuthFailed value)?  authFailed,TResult? Function( LatticeEvent_VersionMismatch value)?  versionMismatch,TResult? Function( LatticeEvent_PeerBusy value)?  peerBusy,TResult? Function( LatticeEvent_BadTicket value)?  badTicket,TResult? Function( LatticeEvent_Retrying value)?  retrying,}){
final _that = this;
switch (_that) {
case LatticeEvent_Listening() when listening != null:
return listening(_that);case LatticeEvent_ListeningStopped() when listeningStopped != null:
return listeningStopped(_that);case LatticeEvent_PeerConnected() when peerConnected != null:
return peerConnected(_that);case LatticeEvent_Resumed() when resumed != null:
return resumed(_that);case LatticeEvent_TrustChanged() when trustChanged != null:
return trustChanged(_that);case LatticeEvent_Reconnecting() when reconnecting != null:
return reconnecting(_that);case LatticeEvent_Link() when link != null:
return link(_that);case LatticeEvent_Message() when message != null:
return message(_that);case LatticeEvent_PeerDisconnected() when peerDisconnected != null:
return peerDisconnected(_that);case LatticeEvent_Error() when error != null:
return error(_that);case LatticeEvent_AuthFailed() when authFailed != null:
return authFailed(_that);case LatticeEvent_VersionMismatch() when versionMismatch != null:
return versionMismatch(_that);case LatticeEvent_PeerBusy() when peerBusy != null:
return peerBusy(_that);case LatticeEvent_BadTicket() when badTicket != null:
return badTicket(_that);case LatticeEvent_Retrying() when retrying != null:
return retrying(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( String ticket)?  listening,TResult Function()?  listeningStopped,TResult Function( String peerIdHex,  String rootFingerprint,  String safetyNumber,  String rootIdHex,  TrustState trust)?  peerConnected,TResult Function( String peerIdHex,  String rootFingerprint,  String safetyNumber,  String rootIdHex,  TrustState trust)?  resumed,TResult Function( String peerIdHex,  TrustState trust)?  trustChanged,TResult Function( String peerIdHex)?  reconnecting,TResult Function( String peerIdHex,  bool direct,  int? rttMs)?  link,TResult Function( String peerIdHex,  String body)?  message,TResult Function( String peerIdHex)?  peerDisconnected,TResult Function( String message)?  error,TResult Function( String peerIdHex,  String message)?  authFailed,TResult Function( String peerIdHex,  String message)?  versionMismatch,TResult Function( String peerIdHex)?  peerBusy,TResult Function( String message)?  badTicket,TResult Function( String peerIdHex,  int attempt)?  retrying,required TResult orElse(),}) {final _that = this;
switch (_that) {
case LatticeEvent_Listening() when listening != null:
return listening(_that.ticket);case LatticeEvent_ListeningStopped() when listeningStopped != null:
return listeningStopped();case LatticeEvent_PeerConnected() when peerConnected != null:
return peerConnected(_that.peerIdHex,_that.rootFingerprint,_that.safetyNumber,_that.rootIdHex,_that.trust);case LatticeEvent_Resumed() when resumed != null:
return resumed(_that.peerIdHex,_that.rootFingerprint,_that.safetyNumber,_that.rootIdHex,_that.trust);case LatticeEvent_TrustChanged() when trustChanged != null:
return trustChanged(_that.peerIdHex,_that.trust);case LatticeEvent_Reconnecting() when reconnecting != null:
return reconnecting(_that.peerIdHex);case LatticeEvent_Link() when link != null:
return link(_that.peerIdHex,_that.direct,_that.rttMs);case LatticeEvent_Message() when message != null:
return message(_that.peerIdHex,_that.body);case LatticeEvent_PeerDisconnected() when peerDisconnected != null:
return peerDisconnected(_that.peerIdHex);case LatticeEvent_Error() when error != null:
return error(_that.message);case LatticeEvent_AuthFailed() when authFailed != null:
return authFailed(_that.peerIdHex,_that.message);case LatticeEvent_VersionMismatch() when versionMismatch != null:
return versionMismatch(_that.peerIdHex,_that.message);case LatticeEvent_PeerBusy() when peerBusy != null:
return peerBusy(_that.peerIdHex);case LatticeEvent_BadTicket() when badTicket != null:
return badTicket(_that.message);case LatticeEvent_Retrying() when retrying != null:
return retrying(_that.peerIdHex,_that.attempt);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( String ticket)  listening,required TResult Function()  listeningStopped,required TResult Function( String peerIdHex,  String rootFingerprint,  String safetyNumber,  String rootIdHex,  TrustState trust)  peerConnected,required TResult Function( String peerIdHex,  String rootFingerprint,  String safetyNumber,  String rootIdHex,  TrustState trust)  resumed,required TResult Function( String peerIdHex,  TrustState trust)  trustChanged,required TResult Function( String peerIdHex)  reconnecting,required TResult Function( String peerIdHex,  bool direct,  int? rttMs)  link,required TResult Function( String peerIdHex,  String body)  message,required TResult Function( String peerIdHex)  peerDisconnected,required TResult Function( String message)  error,required TResult Function( String peerIdHex,  String message)  authFailed,required TResult Function( String peerIdHex,  String message)  versionMismatch,required TResult Function( String peerIdHex)  peerBusy,required TResult Function( String message)  badTicket,required TResult Function( String peerIdHex,  int attempt)  retrying,}) {final _that = this;
switch (_that) {
case LatticeEvent_Listening():
return listening(_that.ticket);case LatticeEvent_ListeningStopped():
return listeningStopped();case LatticeEvent_PeerConnected():
return peerConnected(_that.peerIdHex,_that.rootFingerprint,_that.safetyNumber,_that.rootIdHex,_that.trust);case LatticeEvent_Resumed():
return resumed(_that.peerIdHex,_that.rootFingerprint,_that.safetyNumber,_that.rootIdHex,_that.trust);case LatticeEvent_TrustChanged():
return trustChanged(_that.peerIdHex,_that.trust);case LatticeEvent_Reconnecting():
return reconnecting(_that.peerIdHex);case LatticeEvent_Link():
return link(_that.peerIdHex,_that.direct,_that.rttMs);case LatticeEvent_Message():
return message(_that.peerIdHex,_that.body);case LatticeEvent_PeerDisconnected():
return peerDisconnected(_that.peerIdHex);case LatticeEvent_Error():
return error(_that.message);case LatticeEvent_AuthFailed():
return authFailed(_that.peerIdHex,_that.message);case LatticeEvent_VersionMismatch():
return versionMismatch(_that.peerIdHex,_that.message);case LatticeEvent_PeerBusy():
return peerBusy(_that.peerIdHex);case LatticeEvent_BadTicket():
return badTicket(_that.message);case LatticeEvent_Retrying():
return retrying(_that.peerIdHex,_that.attempt);}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( String ticket)?  listening,TResult? Function()?  listeningStopped,TResult? Function( String peerIdHex,  String rootFingerprint,  String safetyNumber,  String rootIdHex,  TrustState trust)?  peerConnected,TResult? Function( String peerIdHex,  String rootFingerprint,  String safetyNumber,  String rootIdHex,  TrustState trust)?  resumed,TResult? Function( String peerIdHex,  TrustState trust)?  trustChanged,TResult? Function( String peerIdHex)?  reconnecting,TResult? Function( String peerIdHex,  bool direct,  int? rttMs)?  link,TResult? Function( String peerIdHex,  String body)?  message,TResult? Function( String peerIdHex)?  peerDisconnected,TResult? Function( String message)?  error,TResult? Function( String peerIdHex,  String message)?  authFailed,TResult? Function( String peerIdHex,  String message)?  versionMismatch,TResult? Function( String peerIdHex)?  peerBusy,TResult? Function( String message)?  badTicket,TResult? Function( String peerIdHex,  int attempt)?  retrying,}) {final _that = this;
switch (_that) {
case LatticeEvent_Listening() when listening != null:
return listening(_that.ticket);case LatticeEvent_ListeningStopped() when listeningStopped != null:
return listeningStopped();case LatticeEvent_PeerConnected() when peerConnected != null:
return peerConnected(_that.peerIdHex,_that.rootFingerprint,_that.safetyNumber,_that.rootIdHex,_that.trust);case LatticeEvent_Resumed() when resumed != null:
return resumed(_that.peerIdHex,_that.rootFingerprint,_that.safetyNumber,_that.rootIdHex,_that.trust);case LatticeEvent_TrustChanged() when trustChanged != null:
return trustChanged(_that.peerIdHex,_that.trust);case LatticeEvent_Reconnecting() when reconnecting != null:
return reconnecting(_that.peerIdHex);case LatticeEvent_Link() when link != null:
return link(_that.peerIdHex,_that.direct,_that.rttMs);case LatticeEvent_Message() when message != null:
return message(_that.peerIdHex,_that.body);case LatticeEvent_PeerDisconnected() when peerDisconnected != null:
return peerDisconnected(_that.peerIdHex);case LatticeEvent_Error() when error != null:
return error(_that.message);case LatticeEvent_AuthFailed() when authFailed != null:
return authFailed(_that.peerIdHex,_that.message);case LatticeEvent_VersionMismatch() when versionMismatch != null:
return versionMismatch(_that.peerIdHex,_that.message);case LatticeEvent_PeerBusy() when peerBusy != null:
return peerBusy(_that.peerIdHex);case LatticeEvent_BadTicket() when badTicket != null:
return badTicket(_that.message);case LatticeEvent_Retrying() when retrying != null:
return retrying(_that.peerIdHex,_that.attempt);case _:
  return null;

}
}

}

/// @nodoc


class LatticeEvent_Listening extends LatticeEvent {
  const LatticeEvent_Listening({required this.ticket}): super._();
  

 final  String ticket;

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$LatticeEvent_ListeningCopyWith<LatticeEvent_Listening> get copyWith => _$LatticeEvent_ListeningCopyWithImpl<LatticeEvent_Listening>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is LatticeEvent_Listening&&(identical(other.ticket, ticket) || other.ticket == ticket));
}


@override
int get hashCode => Object.hash(runtimeType,ticket);

@override
String toString() {
  return 'LatticeEvent.listening(ticket: $ticket)';
}


}

/// @nodoc
abstract mixin class $LatticeEvent_ListeningCopyWith<$Res> implements $LatticeEventCopyWith<$Res> {
  factory $LatticeEvent_ListeningCopyWith(LatticeEvent_Listening value, $Res Function(LatticeEvent_Listening) _then) = _$LatticeEvent_ListeningCopyWithImpl;
@useResult
$Res call({
 String ticket
});




}
/// @nodoc
class _$LatticeEvent_ListeningCopyWithImpl<$Res>
    implements $LatticeEvent_ListeningCopyWith<$Res> {
  _$LatticeEvent_ListeningCopyWithImpl(this._self, this._then);

  final LatticeEvent_Listening _self;
  final $Res Function(LatticeEvent_Listening) _then;

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? ticket = null,}) {
  return _then(LatticeEvent_Listening(
ticket: null == ticket ? _self.ticket : ticket // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class LatticeEvent_ListeningStopped extends LatticeEvent {
  const LatticeEvent_ListeningStopped(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is LatticeEvent_ListeningStopped);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'LatticeEvent.listeningStopped()';
}


}




/// @nodoc


class LatticeEvent_PeerConnected extends LatticeEvent {
  const LatticeEvent_PeerConnected({required this.peerIdHex, required this.rootFingerprint, required this.safetyNumber, required this.rootIdHex, required this.trust}): super._();
  

 final  String peerIdHex;
 final  String rootFingerprint;
 final  String safetyNumber;
 final  String rootIdHex;
 final  TrustState trust;

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$LatticeEvent_PeerConnectedCopyWith<LatticeEvent_PeerConnected> get copyWith => _$LatticeEvent_PeerConnectedCopyWithImpl<LatticeEvent_PeerConnected>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is LatticeEvent_PeerConnected&&(identical(other.peerIdHex, peerIdHex) || other.peerIdHex == peerIdHex)&&(identical(other.rootFingerprint, rootFingerprint) || other.rootFingerprint == rootFingerprint)&&(identical(other.safetyNumber, safetyNumber) || other.safetyNumber == safetyNumber)&&(identical(other.rootIdHex, rootIdHex) || other.rootIdHex == rootIdHex)&&(identical(other.trust, trust) || other.trust == trust));
}


@override
int get hashCode => Object.hash(runtimeType,peerIdHex,rootFingerprint,safetyNumber,rootIdHex,trust);

@override
String toString() {
  return 'LatticeEvent.peerConnected(peerIdHex: $peerIdHex, rootFingerprint: $rootFingerprint, safetyNumber: $safetyNumber, rootIdHex: $rootIdHex, trust: $trust)';
}


}

/// @nodoc
abstract mixin class $LatticeEvent_PeerConnectedCopyWith<$Res> implements $LatticeEventCopyWith<$Res> {
  factory $LatticeEvent_PeerConnectedCopyWith(LatticeEvent_PeerConnected value, $Res Function(LatticeEvent_PeerConnected) _then) = _$LatticeEvent_PeerConnectedCopyWithImpl;
@useResult
$Res call({
 String peerIdHex, String rootFingerprint, String safetyNumber, String rootIdHex, TrustState trust
});


$TrustStateCopyWith<$Res> get trust;

}
/// @nodoc
class _$LatticeEvent_PeerConnectedCopyWithImpl<$Res>
    implements $LatticeEvent_PeerConnectedCopyWith<$Res> {
  _$LatticeEvent_PeerConnectedCopyWithImpl(this._self, this._then);

  final LatticeEvent_PeerConnected _self;
  final $Res Function(LatticeEvent_PeerConnected) _then;

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? peerIdHex = null,Object? rootFingerprint = null,Object? safetyNumber = null,Object? rootIdHex = null,Object? trust = null,}) {
  return _then(LatticeEvent_PeerConnected(
peerIdHex: null == peerIdHex ? _self.peerIdHex : peerIdHex // ignore: cast_nullable_to_non_nullable
as String,rootFingerprint: null == rootFingerprint ? _self.rootFingerprint : rootFingerprint // ignore: cast_nullable_to_non_nullable
as String,safetyNumber: null == safetyNumber ? _self.safetyNumber : safetyNumber // ignore: cast_nullable_to_non_nullable
as String,rootIdHex: null == rootIdHex ? _self.rootIdHex : rootIdHex // ignore: cast_nullable_to_non_nullable
as String,trust: null == trust ? _self.trust : trust // ignore: cast_nullable_to_non_nullable
as TrustState,
  ));
}

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$TrustStateCopyWith<$Res> get trust {
  
  return $TrustStateCopyWith<$Res>(_self.trust, (value) {
    return _then(_self.copyWith(trust: value));
  });
}
}

/// @nodoc


class LatticeEvent_Resumed extends LatticeEvent {
  const LatticeEvent_Resumed({required this.peerIdHex, required this.rootFingerprint, required this.safetyNumber, required this.rootIdHex, required this.trust}): super._();
  

 final  String peerIdHex;
 final  String rootFingerprint;
 final  String safetyNumber;
 final  String rootIdHex;
 final  TrustState trust;

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$LatticeEvent_ResumedCopyWith<LatticeEvent_Resumed> get copyWith => _$LatticeEvent_ResumedCopyWithImpl<LatticeEvent_Resumed>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is LatticeEvent_Resumed&&(identical(other.peerIdHex, peerIdHex) || other.peerIdHex == peerIdHex)&&(identical(other.rootFingerprint, rootFingerprint) || other.rootFingerprint == rootFingerprint)&&(identical(other.safetyNumber, safetyNumber) || other.safetyNumber == safetyNumber)&&(identical(other.rootIdHex, rootIdHex) || other.rootIdHex == rootIdHex)&&(identical(other.trust, trust) || other.trust == trust));
}


@override
int get hashCode => Object.hash(runtimeType,peerIdHex,rootFingerprint,safetyNumber,rootIdHex,trust);

@override
String toString() {
  return 'LatticeEvent.resumed(peerIdHex: $peerIdHex, rootFingerprint: $rootFingerprint, safetyNumber: $safetyNumber, rootIdHex: $rootIdHex, trust: $trust)';
}


}

/// @nodoc
abstract mixin class $LatticeEvent_ResumedCopyWith<$Res> implements $LatticeEventCopyWith<$Res> {
  factory $LatticeEvent_ResumedCopyWith(LatticeEvent_Resumed value, $Res Function(LatticeEvent_Resumed) _then) = _$LatticeEvent_ResumedCopyWithImpl;
@useResult
$Res call({
 String peerIdHex, String rootFingerprint, String safetyNumber, String rootIdHex, TrustState trust
});


$TrustStateCopyWith<$Res> get trust;

}
/// @nodoc
class _$LatticeEvent_ResumedCopyWithImpl<$Res>
    implements $LatticeEvent_ResumedCopyWith<$Res> {
  _$LatticeEvent_ResumedCopyWithImpl(this._self, this._then);

  final LatticeEvent_Resumed _self;
  final $Res Function(LatticeEvent_Resumed) _then;

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? peerIdHex = null,Object? rootFingerprint = null,Object? safetyNumber = null,Object? rootIdHex = null,Object? trust = null,}) {
  return _then(LatticeEvent_Resumed(
peerIdHex: null == peerIdHex ? _self.peerIdHex : peerIdHex // ignore: cast_nullable_to_non_nullable
as String,rootFingerprint: null == rootFingerprint ? _self.rootFingerprint : rootFingerprint // ignore: cast_nullable_to_non_nullable
as String,safetyNumber: null == safetyNumber ? _self.safetyNumber : safetyNumber // ignore: cast_nullable_to_non_nullable
as String,rootIdHex: null == rootIdHex ? _self.rootIdHex : rootIdHex // ignore: cast_nullable_to_non_nullable
as String,trust: null == trust ? _self.trust : trust // ignore: cast_nullable_to_non_nullable
as TrustState,
  ));
}

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$TrustStateCopyWith<$Res> get trust {
  
  return $TrustStateCopyWith<$Res>(_self.trust, (value) {
    return _then(_self.copyWith(trust: value));
  });
}
}

/// @nodoc


class LatticeEvent_TrustChanged extends LatticeEvent {
  const LatticeEvent_TrustChanged({required this.peerIdHex, required this.trust}): super._();
  

 final  String peerIdHex;
 final  TrustState trust;

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$LatticeEvent_TrustChangedCopyWith<LatticeEvent_TrustChanged> get copyWith => _$LatticeEvent_TrustChangedCopyWithImpl<LatticeEvent_TrustChanged>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is LatticeEvent_TrustChanged&&(identical(other.peerIdHex, peerIdHex) || other.peerIdHex == peerIdHex)&&(identical(other.trust, trust) || other.trust == trust));
}


@override
int get hashCode => Object.hash(runtimeType,peerIdHex,trust);

@override
String toString() {
  return 'LatticeEvent.trustChanged(peerIdHex: $peerIdHex, trust: $trust)';
}


}

/// @nodoc
abstract mixin class $LatticeEvent_TrustChangedCopyWith<$Res> implements $LatticeEventCopyWith<$Res> {
  factory $LatticeEvent_TrustChangedCopyWith(LatticeEvent_TrustChanged value, $Res Function(LatticeEvent_TrustChanged) _then) = _$LatticeEvent_TrustChangedCopyWithImpl;
@useResult
$Res call({
 String peerIdHex, TrustState trust
});


$TrustStateCopyWith<$Res> get trust;

}
/// @nodoc
class _$LatticeEvent_TrustChangedCopyWithImpl<$Res>
    implements $LatticeEvent_TrustChangedCopyWith<$Res> {
  _$LatticeEvent_TrustChangedCopyWithImpl(this._self, this._then);

  final LatticeEvent_TrustChanged _self;
  final $Res Function(LatticeEvent_TrustChanged) _then;

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? peerIdHex = null,Object? trust = null,}) {
  return _then(LatticeEvent_TrustChanged(
peerIdHex: null == peerIdHex ? _self.peerIdHex : peerIdHex // ignore: cast_nullable_to_non_nullable
as String,trust: null == trust ? _self.trust : trust // ignore: cast_nullable_to_non_nullable
as TrustState,
  ));
}

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$TrustStateCopyWith<$Res> get trust {
  
  return $TrustStateCopyWith<$Res>(_self.trust, (value) {
    return _then(_self.copyWith(trust: value));
  });
}
}

/// @nodoc


class LatticeEvent_Reconnecting extends LatticeEvent {
  const LatticeEvent_Reconnecting({required this.peerIdHex}): super._();
  

 final  String peerIdHex;

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$LatticeEvent_ReconnectingCopyWith<LatticeEvent_Reconnecting> get copyWith => _$LatticeEvent_ReconnectingCopyWithImpl<LatticeEvent_Reconnecting>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is LatticeEvent_Reconnecting&&(identical(other.peerIdHex, peerIdHex) || other.peerIdHex == peerIdHex));
}


@override
int get hashCode => Object.hash(runtimeType,peerIdHex);

@override
String toString() {
  return 'LatticeEvent.reconnecting(peerIdHex: $peerIdHex)';
}


}

/// @nodoc
abstract mixin class $LatticeEvent_ReconnectingCopyWith<$Res> implements $LatticeEventCopyWith<$Res> {
  factory $LatticeEvent_ReconnectingCopyWith(LatticeEvent_Reconnecting value, $Res Function(LatticeEvent_Reconnecting) _then) = _$LatticeEvent_ReconnectingCopyWithImpl;
@useResult
$Res call({
 String peerIdHex
});




}
/// @nodoc
class _$LatticeEvent_ReconnectingCopyWithImpl<$Res>
    implements $LatticeEvent_ReconnectingCopyWith<$Res> {
  _$LatticeEvent_ReconnectingCopyWithImpl(this._self, this._then);

  final LatticeEvent_Reconnecting _self;
  final $Res Function(LatticeEvent_Reconnecting) _then;

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? peerIdHex = null,}) {
  return _then(LatticeEvent_Reconnecting(
peerIdHex: null == peerIdHex ? _self.peerIdHex : peerIdHex // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class LatticeEvent_Link extends LatticeEvent {
  const LatticeEvent_Link({required this.peerIdHex, required this.direct, this.rttMs}): super._();
  

 final  String peerIdHex;
 final  bool direct;
 final  int? rttMs;

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$LatticeEvent_LinkCopyWith<LatticeEvent_Link> get copyWith => _$LatticeEvent_LinkCopyWithImpl<LatticeEvent_Link>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is LatticeEvent_Link&&(identical(other.peerIdHex, peerIdHex) || other.peerIdHex == peerIdHex)&&(identical(other.direct, direct) || other.direct == direct)&&(identical(other.rttMs, rttMs) || other.rttMs == rttMs));
}


@override
int get hashCode => Object.hash(runtimeType,peerIdHex,direct,rttMs);

@override
String toString() {
  return 'LatticeEvent.link(peerIdHex: $peerIdHex, direct: $direct, rttMs: $rttMs)';
}


}

/// @nodoc
abstract mixin class $LatticeEvent_LinkCopyWith<$Res> implements $LatticeEventCopyWith<$Res> {
  factory $LatticeEvent_LinkCopyWith(LatticeEvent_Link value, $Res Function(LatticeEvent_Link) _then) = _$LatticeEvent_LinkCopyWithImpl;
@useResult
$Res call({
 String peerIdHex, bool direct, int? rttMs
});




}
/// @nodoc
class _$LatticeEvent_LinkCopyWithImpl<$Res>
    implements $LatticeEvent_LinkCopyWith<$Res> {
  _$LatticeEvent_LinkCopyWithImpl(this._self, this._then);

  final LatticeEvent_Link _self;
  final $Res Function(LatticeEvent_Link) _then;

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? peerIdHex = null,Object? direct = null,Object? rttMs = freezed,}) {
  return _then(LatticeEvent_Link(
peerIdHex: null == peerIdHex ? _self.peerIdHex : peerIdHex // ignore: cast_nullable_to_non_nullable
as String,direct: null == direct ? _self.direct : direct // ignore: cast_nullable_to_non_nullable
as bool,rttMs: freezed == rttMs ? _self.rttMs : rttMs // ignore: cast_nullable_to_non_nullable
as int?,
  ));
}


}

/// @nodoc


class LatticeEvent_Message extends LatticeEvent {
  const LatticeEvent_Message({required this.peerIdHex, required this.body}): super._();
  

 final  String peerIdHex;
 final  String body;

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$LatticeEvent_MessageCopyWith<LatticeEvent_Message> get copyWith => _$LatticeEvent_MessageCopyWithImpl<LatticeEvent_Message>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is LatticeEvent_Message&&(identical(other.peerIdHex, peerIdHex) || other.peerIdHex == peerIdHex)&&(identical(other.body, body) || other.body == body));
}


@override
int get hashCode => Object.hash(runtimeType,peerIdHex,body);

@override
String toString() {
  return 'LatticeEvent.message(peerIdHex: $peerIdHex, body: $body)';
}


}

/// @nodoc
abstract mixin class $LatticeEvent_MessageCopyWith<$Res> implements $LatticeEventCopyWith<$Res> {
  factory $LatticeEvent_MessageCopyWith(LatticeEvent_Message value, $Res Function(LatticeEvent_Message) _then) = _$LatticeEvent_MessageCopyWithImpl;
@useResult
$Res call({
 String peerIdHex, String body
});




}
/// @nodoc
class _$LatticeEvent_MessageCopyWithImpl<$Res>
    implements $LatticeEvent_MessageCopyWith<$Res> {
  _$LatticeEvent_MessageCopyWithImpl(this._self, this._then);

  final LatticeEvent_Message _self;
  final $Res Function(LatticeEvent_Message) _then;

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? peerIdHex = null,Object? body = null,}) {
  return _then(LatticeEvent_Message(
peerIdHex: null == peerIdHex ? _self.peerIdHex : peerIdHex // ignore: cast_nullable_to_non_nullable
as String,body: null == body ? _self.body : body // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class LatticeEvent_PeerDisconnected extends LatticeEvent {
  const LatticeEvent_PeerDisconnected({required this.peerIdHex}): super._();
  

 final  String peerIdHex;

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$LatticeEvent_PeerDisconnectedCopyWith<LatticeEvent_PeerDisconnected> get copyWith => _$LatticeEvent_PeerDisconnectedCopyWithImpl<LatticeEvent_PeerDisconnected>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is LatticeEvent_PeerDisconnected&&(identical(other.peerIdHex, peerIdHex) || other.peerIdHex == peerIdHex));
}


@override
int get hashCode => Object.hash(runtimeType,peerIdHex);

@override
String toString() {
  return 'LatticeEvent.peerDisconnected(peerIdHex: $peerIdHex)';
}


}

/// @nodoc
abstract mixin class $LatticeEvent_PeerDisconnectedCopyWith<$Res> implements $LatticeEventCopyWith<$Res> {
  factory $LatticeEvent_PeerDisconnectedCopyWith(LatticeEvent_PeerDisconnected value, $Res Function(LatticeEvent_PeerDisconnected) _then) = _$LatticeEvent_PeerDisconnectedCopyWithImpl;
@useResult
$Res call({
 String peerIdHex
});




}
/// @nodoc
class _$LatticeEvent_PeerDisconnectedCopyWithImpl<$Res>
    implements $LatticeEvent_PeerDisconnectedCopyWith<$Res> {
  _$LatticeEvent_PeerDisconnectedCopyWithImpl(this._self, this._then);

  final LatticeEvent_PeerDisconnected _self;
  final $Res Function(LatticeEvent_PeerDisconnected) _then;

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? peerIdHex = null,}) {
  return _then(LatticeEvent_PeerDisconnected(
peerIdHex: null == peerIdHex ? _self.peerIdHex : peerIdHex // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class LatticeEvent_Error extends LatticeEvent {
  const LatticeEvent_Error({required this.message}): super._();
  

 final  String message;

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$LatticeEvent_ErrorCopyWith<LatticeEvent_Error> get copyWith => _$LatticeEvent_ErrorCopyWithImpl<LatticeEvent_Error>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is LatticeEvent_Error&&(identical(other.message, message) || other.message == message));
}


@override
int get hashCode => Object.hash(runtimeType,message);

@override
String toString() {
  return 'LatticeEvent.error(message: $message)';
}


}

/// @nodoc
abstract mixin class $LatticeEvent_ErrorCopyWith<$Res> implements $LatticeEventCopyWith<$Res> {
  factory $LatticeEvent_ErrorCopyWith(LatticeEvent_Error value, $Res Function(LatticeEvent_Error) _then) = _$LatticeEvent_ErrorCopyWithImpl;
@useResult
$Res call({
 String message
});




}
/// @nodoc
class _$LatticeEvent_ErrorCopyWithImpl<$Res>
    implements $LatticeEvent_ErrorCopyWith<$Res> {
  _$LatticeEvent_ErrorCopyWithImpl(this._self, this._then);

  final LatticeEvent_Error _self;
  final $Res Function(LatticeEvent_Error) _then;

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? message = null,}) {
  return _then(LatticeEvent_Error(
message: null == message ? _self.message : message // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class LatticeEvent_AuthFailed extends LatticeEvent {
  const LatticeEvent_AuthFailed({required this.peerIdHex, required this.message}): super._();
  

 final  String peerIdHex;
 final  String message;

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$LatticeEvent_AuthFailedCopyWith<LatticeEvent_AuthFailed> get copyWith => _$LatticeEvent_AuthFailedCopyWithImpl<LatticeEvent_AuthFailed>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is LatticeEvent_AuthFailed&&(identical(other.peerIdHex, peerIdHex) || other.peerIdHex == peerIdHex)&&(identical(other.message, message) || other.message == message));
}


@override
int get hashCode => Object.hash(runtimeType,peerIdHex,message);

@override
String toString() {
  return 'LatticeEvent.authFailed(peerIdHex: $peerIdHex, message: $message)';
}


}

/// @nodoc
abstract mixin class $LatticeEvent_AuthFailedCopyWith<$Res> implements $LatticeEventCopyWith<$Res> {
  factory $LatticeEvent_AuthFailedCopyWith(LatticeEvent_AuthFailed value, $Res Function(LatticeEvent_AuthFailed) _then) = _$LatticeEvent_AuthFailedCopyWithImpl;
@useResult
$Res call({
 String peerIdHex, String message
});




}
/// @nodoc
class _$LatticeEvent_AuthFailedCopyWithImpl<$Res>
    implements $LatticeEvent_AuthFailedCopyWith<$Res> {
  _$LatticeEvent_AuthFailedCopyWithImpl(this._self, this._then);

  final LatticeEvent_AuthFailed _self;
  final $Res Function(LatticeEvent_AuthFailed) _then;

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? peerIdHex = null,Object? message = null,}) {
  return _then(LatticeEvent_AuthFailed(
peerIdHex: null == peerIdHex ? _self.peerIdHex : peerIdHex // ignore: cast_nullable_to_non_nullable
as String,message: null == message ? _self.message : message // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class LatticeEvent_VersionMismatch extends LatticeEvent {
  const LatticeEvent_VersionMismatch({required this.peerIdHex, required this.message}): super._();
  

 final  String peerIdHex;
 final  String message;

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$LatticeEvent_VersionMismatchCopyWith<LatticeEvent_VersionMismatch> get copyWith => _$LatticeEvent_VersionMismatchCopyWithImpl<LatticeEvent_VersionMismatch>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is LatticeEvent_VersionMismatch&&(identical(other.peerIdHex, peerIdHex) || other.peerIdHex == peerIdHex)&&(identical(other.message, message) || other.message == message));
}


@override
int get hashCode => Object.hash(runtimeType,peerIdHex,message);

@override
String toString() {
  return 'LatticeEvent.versionMismatch(peerIdHex: $peerIdHex, message: $message)';
}


}

/// @nodoc
abstract mixin class $LatticeEvent_VersionMismatchCopyWith<$Res> implements $LatticeEventCopyWith<$Res> {
  factory $LatticeEvent_VersionMismatchCopyWith(LatticeEvent_VersionMismatch value, $Res Function(LatticeEvent_VersionMismatch) _then) = _$LatticeEvent_VersionMismatchCopyWithImpl;
@useResult
$Res call({
 String peerIdHex, String message
});




}
/// @nodoc
class _$LatticeEvent_VersionMismatchCopyWithImpl<$Res>
    implements $LatticeEvent_VersionMismatchCopyWith<$Res> {
  _$LatticeEvent_VersionMismatchCopyWithImpl(this._self, this._then);

  final LatticeEvent_VersionMismatch _self;
  final $Res Function(LatticeEvent_VersionMismatch) _then;

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? peerIdHex = null,Object? message = null,}) {
  return _then(LatticeEvent_VersionMismatch(
peerIdHex: null == peerIdHex ? _self.peerIdHex : peerIdHex // ignore: cast_nullable_to_non_nullable
as String,message: null == message ? _self.message : message // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class LatticeEvent_PeerBusy extends LatticeEvent {
  const LatticeEvent_PeerBusy({required this.peerIdHex}): super._();
  

 final  String peerIdHex;

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$LatticeEvent_PeerBusyCopyWith<LatticeEvent_PeerBusy> get copyWith => _$LatticeEvent_PeerBusyCopyWithImpl<LatticeEvent_PeerBusy>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is LatticeEvent_PeerBusy&&(identical(other.peerIdHex, peerIdHex) || other.peerIdHex == peerIdHex));
}


@override
int get hashCode => Object.hash(runtimeType,peerIdHex);

@override
String toString() {
  return 'LatticeEvent.peerBusy(peerIdHex: $peerIdHex)';
}


}

/// @nodoc
abstract mixin class $LatticeEvent_PeerBusyCopyWith<$Res> implements $LatticeEventCopyWith<$Res> {
  factory $LatticeEvent_PeerBusyCopyWith(LatticeEvent_PeerBusy value, $Res Function(LatticeEvent_PeerBusy) _then) = _$LatticeEvent_PeerBusyCopyWithImpl;
@useResult
$Res call({
 String peerIdHex
});




}
/// @nodoc
class _$LatticeEvent_PeerBusyCopyWithImpl<$Res>
    implements $LatticeEvent_PeerBusyCopyWith<$Res> {
  _$LatticeEvent_PeerBusyCopyWithImpl(this._self, this._then);

  final LatticeEvent_PeerBusy _self;
  final $Res Function(LatticeEvent_PeerBusy) _then;

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? peerIdHex = null,}) {
  return _then(LatticeEvent_PeerBusy(
peerIdHex: null == peerIdHex ? _self.peerIdHex : peerIdHex // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class LatticeEvent_BadTicket extends LatticeEvent {
  const LatticeEvent_BadTicket({required this.message}): super._();
  

 final  String message;

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$LatticeEvent_BadTicketCopyWith<LatticeEvent_BadTicket> get copyWith => _$LatticeEvent_BadTicketCopyWithImpl<LatticeEvent_BadTicket>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is LatticeEvent_BadTicket&&(identical(other.message, message) || other.message == message));
}


@override
int get hashCode => Object.hash(runtimeType,message);

@override
String toString() {
  return 'LatticeEvent.badTicket(message: $message)';
}


}

/// @nodoc
abstract mixin class $LatticeEvent_BadTicketCopyWith<$Res> implements $LatticeEventCopyWith<$Res> {
  factory $LatticeEvent_BadTicketCopyWith(LatticeEvent_BadTicket value, $Res Function(LatticeEvent_BadTicket) _then) = _$LatticeEvent_BadTicketCopyWithImpl;
@useResult
$Res call({
 String message
});




}
/// @nodoc
class _$LatticeEvent_BadTicketCopyWithImpl<$Res>
    implements $LatticeEvent_BadTicketCopyWith<$Res> {
  _$LatticeEvent_BadTicketCopyWithImpl(this._self, this._then);

  final LatticeEvent_BadTicket _self;
  final $Res Function(LatticeEvent_BadTicket) _then;

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? message = null,}) {
  return _then(LatticeEvent_BadTicket(
message: null == message ? _self.message : message // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class LatticeEvent_Retrying extends LatticeEvent {
  const LatticeEvent_Retrying({required this.peerIdHex, required this.attempt}): super._();
  

 final  String peerIdHex;
 final  int attempt;

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$LatticeEvent_RetryingCopyWith<LatticeEvent_Retrying> get copyWith => _$LatticeEvent_RetryingCopyWithImpl<LatticeEvent_Retrying>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is LatticeEvent_Retrying&&(identical(other.peerIdHex, peerIdHex) || other.peerIdHex == peerIdHex)&&(identical(other.attempt, attempt) || other.attempt == attempt));
}


@override
int get hashCode => Object.hash(runtimeType,peerIdHex,attempt);

@override
String toString() {
  return 'LatticeEvent.retrying(peerIdHex: $peerIdHex, attempt: $attempt)';
}


}

/// @nodoc
abstract mixin class $LatticeEvent_RetryingCopyWith<$Res> implements $LatticeEventCopyWith<$Res> {
  factory $LatticeEvent_RetryingCopyWith(LatticeEvent_Retrying value, $Res Function(LatticeEvent_Retrying) _then) = _$LatticeEvent_RetryingCopyWithImpl;
@useResult
$Res call({
 String peerIdHex, int attempt
});




}
/// @nodoc
class _$LatticeEvent_RetryingCopyWithImpl<$Res>
    implements $LatticeEvent_RetryingCopyWith<$Res> {
  _$LatticeEvent_RetryingCopyWithImpl(this._self, this._then);

  final LatticeEvent_Retrying _self;
  final $Res Function(LatticeEvent_Retrying) _then;

/// Create a copy of LatticeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? peerIdHex = null,Object? attempt = null,}) {
  return _then(LatticeEvent_Retrying(
peerIdHex: null == peerIdHex ? _self.peerIdHex : peerIdHex // ignore: cast_nullable_to_non_nullable
as String,attempt: null == attempt ? _self.attempt : attempt // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}

/// @nodoc
mixin _$TicketOwner {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is TicketOwner);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'TicketOwner()';
}


}

/// @nodoc
class $TicketOwnerCopyWith<$Res>  {
$TicketOwnerCopyWith(TicketOwner _, $Res Function(TicketOwner) __);
}


/// Adds pattern-matching-related methods to [TicketOwner].
extension TicketOwnerPatterns on TicketOwner {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( TicketOwner_Own value)?  own,TResult Function( TicketOwner_Contact value)?  contact,TResult Function( TicketOwner_Other value)?  other,required TResult orElse(),}){
final _that = this;
switch (_that) {
case TicketOwner_Own() when own != null:
return own(_that);case TicketOwner_Contact() when contact != null:
return contact(_that);case TicketOwner_Other() when other != null:
return other(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( TicketOwner_Own value)  own,required TResult Function( TicketOwner_Contact value)  contact,required TResult Function( TicketOwner_Other value)  other,}){
final _that = this;
switch (_that) {
case TicketOwner_Own():
return own(_that);case TicketOwner_Contact():
return contact(_that);case TicketOwner_Other():
return other(_that);}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( TicketOwner_Own value)?  own,TResult? Function( TicketOwner_Contact value)?  contact,TResult? Function( TicketOwner_Other value)?  other,}){
final _that = this;
switch (_that) {
case TicketOwner_Own() when own != null:
return own(_that);case TicketOwner_Contact() when contact != null:
return contact(_that);case TicketOwner_Other() when other != null:
return other(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  own,TResult Function( String name,  String fingerprint)?  contact,TResult Function( String fingerprint)?  other,required TResult orElse(),}) {final _that = this;
switch (_that) {
case TicketOwner_Own() when own != null:
return own();case TicketOwner_Contact() when contact != null:
return contact(_that.name,_that.fingerprint);case TicketOwner_Other() when other != null:
return other(_that.fingerprint);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  own,required TResult Function( String name,  String fingerprint)  contact,required TResult Function( String fingerprint)  other,}) {final _that = this;
switch (_that) {
case TicketOwner_Own():
return own();case TicketOwner_Contact():
return contact(_that.name,_that.fingerprint);case TicketOwner_Other():
return other(_that.fingerprint);}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  own,TResult? Function( String name,  String fingerprint)?  contact,TResult? Function( String fingerprint)?  other,}) {final _that = this;
switch (_that) {
case TicketOwner_Own() when own != null:
return own();case TicketOwner_Contact() when contact != null:
return contact(_that.name,_that.fingerprint);case TicketOwner_Other() when other != null:
return other(_that.fingerprint);case _:
  return null;

}
}

}

/// @nodoc


class TicketOwner_Own extends TicketOwner {
  const TicketOwner_Own(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is TicketOwner_Own);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'TicketOwner.own()';
}


}




/// @nodoc


class TicketOwner_Contact extends TicketOwner {
  const TicketOwner_Contact({required this.name, required this.fingerprint}): super._();
  

 final  String name;
 final  String fingerprint;

/// Create a copy of TicketOwner
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TicketOwner_ContactCopyWith<TicketOwner_Contact> get copyWith => _$TicketOwner_ContactCopyWithImpl<TicketOwner_Contact>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is TicketOwner_Contact&&(identical(other.name, name) || other.name == name)&&(identical(other.fingerprint, fingerprint) || other.fingerprint == fingerprint));
}


@override
int get hashCode => Object.hash(runtimeType,name,fingerprint);

@override
String toString() {
  return 'TicketOwner.contact(name: $name, fingerprint: $fingerprint)';
}


}

/// @nodoc
abstract mixin class $TicketOwner_ContactCopyWith<$Res> implements $TicketOwnerCopyWith<$Res> {
  factory $TicketOwner_ContactCopyWith(TicketOwner_Contact value, $Res Function(TicketOwner_Contact) _then) = _$TicketOwner_ContactCopyWithImpl;
@useResult
$Res call({
 String name, String fingerprint
});




}
/// @nodoc
class _$TicketOwner_ContactCopyWithImpl<$Res>
    implements $TicketOwner_ContactCopyWith<$Res> {
  _$TicketOwner_ContactCopyWithImpl(this._self, this._then);

  final TicketOwner_Contact _self;
  final $Res Function(TicketOwner_Contact) _then;

/// Create a copy of TicketOwner
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? name = null,Object? fingerprint = null,}) {
  return _then(TicketOwner_Contact(
name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,fingerprint: null == fingerprint ? _self.fingerprint : fingerprint // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class TicketOwner_Other extends TicketOwner {
  const TicketOwner_Other({required this.fingerprint}): super._();
  

 final  String fingerprint;

/// Create a copy of TicketOwner
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TicketOwner_OtherCopyWith<TicketOwner_Other> get copyWith => _$TicketOwner_OtherCopyWithImpl<TicketOwner_Other>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is TicketOwner_Other&&(identical(other.fingerprint, fingerprint) || other.fingerprint == fingerprint));
}


@override
int get hashCode => Object.hash(runtimeType,fingerprint);

@override
String toString() {
  return 'TicketOwner.other(fingerprint: $fingerprint)';
}


}

/// @nodoc
abstract mixin class $TicketOwner_OtherCopyWith<$Res> implements $TicketOwnerCopyWith<$Res> {
  factory $TicketOwner_OtherCopyWith(TicketOwner_Other value, $Res Function(TicketOwner_Other) _then) = _$TicketOwner_OtherCopyWithImpl;
@useResult
$Res call({
 String fingerprint
});




}
/// @nodoc
class _$TicketOwner_OtherCopyWithImpl<$Res>
    implements $TicketOwner_OtherCopyWith<$Res> {
  _$TicketOwner_OtherCopyWithImpl(this._self, this._then);

  final TicketOwner_Other _self;
  final $Res Function(TicketOwner_Other) _then;

/// Create a copy of TicketOwner
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? fingerprint = null,}) {
  return _then(TicketOwner_Other(
fingerprint: null == fingerprint ? _self.fingerprint : fingerprint // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc
mixin _$TrustState {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is TrustState);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'TrustState()';
}


}

/// @nodoc
class $TrustStateCopyWith<$Res>  {
$TrustStateCopyWith(TrustState _, $Res Function(TrustState) __);
}


/// Adds pattern-matching-related methods to [TrustState].
extension TrustStatePatterns on TrustState {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( TrustState_Own value)?  own,TResult Function( TrustState_Verified value)?  verified,TResult Function( TrustState_KeyChanged value)?  keyChanged,TResult Function( TrustState_Unverified value)?  unverified,required TResult orElse(),}){
final _that = this;
switch (_that) {
case TrustState_Own() when own != null:
return own(_that);case TrustState_Verified() when verified != null:
return verified(_that);case TrustState_KeyChanged() when keyChanged != null:
return keyChanged(_that);case TrustState_Unverified() when unverified != null:
return unverified(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( TrustState_Own value)  own,required TResult Function( TrustState_Verified value)  verified,required TResult Function( TrustState_KeyChanged value)  keyChanged,required TResult Function( TrustState_Unverified value)  unverified,}){
final _that = this;
switch (_that) {
case TrustState_Own():
return own(_that);case TrustState_Verified():
return verified(_that);case TrustState_KeyChanged():
return keyChanged(_that);case TrustState_Unverified():
return unverified(_that);}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( TrustState_Own value)?  own,TResult? Function( TrustState_Verified value)?  verified,TResult? Function( TrustState_KeyChanged value)?  keyChanged,TResult? Function( TrustState_Unverified value)?  unverified,}){
final _that = this;
switch (_that) {
case TrustState_Own() when own != null:
return own(_that);case TrustState_Verified() when verified != null:
return verified(_that);case TrustState_KeyChanged() when keyChanged != null:
return keyChanged(_that);case TrustState_Unverified() when unverified != null:
return unverified(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  own,TResult Function( String name)?  verified,TResult Function( String name)?  keyChanged,TResult Function()?  unverified,required TResult orElse(),}) {final _that = this;
switch (_that) {
case TrustState_Own() when own != null:
return own();case TrustState_Verified() when verified != null:
return verified(_that.name);case TrustState_KeyChanged() when keyChanged != null:
return keyChanged(_that.name);case TrustState_Unverified() when unverified != null:
return unverified();case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  own,required TResult Function( String name)  verified,required TResult Function( String name)  keyChanged,required TResult Function()  unverified,}) {final _that = this;
switch (_that) {
case TrustState_Own():
return own();case TrustState_Verified():
return verified(_that.name);case TrustState_KeyChanged():
return keyChanged(_that.name);case TrustState_Unverified():
return unverified();}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  own,TResult? Function( String name)?  verified,TResult? Function( String name)?  keyChanged,TResult? Function()?  unverified,}) {final _that = this;
switch (_that) {
case TrustState_Own() when own != null:
return own();case TrustState_Verified() when verified != null:
return verified(_that.name);case TrustState_KeyChanged() when keyChanged != null:
return keyChanged(_that.name);case TrustState_Unverified() when unverified != null:
return unverified();case _:
  return null;

}
}

}

/// @nodoc


class TrustState_Own extends TrustState {
  const TrustState_Own(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is TrustState_Own);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'TrustState.own()';
}


}




/// @nodoc


class TrustState_Verified extends TrustState {
  const TrustState_Verified({required this.name}): super._();
  

 final  String name;

/// Create a copy of TrustState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TrustState_VerifiedCopyWith<TrustState_Verified> get copyWith => _$TrustState_VerifiedCopyWithImpl<TrustState_Verified>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is TrustState_Verified&&(identical(other.name, name) || other.name == name));
}


@override
int get hashCode => Object.hash(runtimeType,name);

@override
String toString() {
  return 'TrustState.verified(name: $name)';
}


}

/// @nodoc
abstract mixin class $TrustState_VerifiedCopyWith<$Res> implements $TrustStateCopyWith<$Res> {
  factory $TrustState_VerifiedCopyWith(TrustState_Verified value, $Res Function(TrustState_Verified) _then) = _$TrustState_VerifiedCopyWithImpl;
@useResult
$Res call({
 String name
});




}
/// @nodoc
class _$TrustState_VerifiedCopyWithImpl<$Res>
    implements $TrustState_VerifiedCopyWith<$Res> {
  _$TrustState_VerifiedCopyWithImpl(this._self, this._then);

  final TrustState_Verified _self;
  final $Res Function(TrustState_Verified) _then;

/// Create a copy of TrustState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? name = null,}) {
  return _then(TrustState_Verified(
name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class TrustState_KeyChanged extends TrustState {
  const TrustState_KeyChanged({required this.name}): super._();
  

 final  String name;

/// Create a copy of TrustState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TrustState_KeyChangedCopyWith<TrustState_KeyChanged> get copyWith => _$TrustState_KeyChangedCopyWithImpl<TrustState_KeyChanged>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is TrustState_KeyChanged&&(identical(other.name, name) || other.name == name));
}


@override
int get hashCode => Object.hash(runtimeType,name);

@override
String toString() {
  return 'TrustState.keyChanged(name: $name)';
}


}

/// @nodoc
abstract mixin class $TrustState_KeyChangedCopyWith<$Res> implements $TrustStateCopyWith<$Res> {
  factory $TrustState_KeyChangedCopyWith(TrustState_KeyChanged value, $Res Function(TrustState_KeyChanged) _then) = _$TrustState_KeyChangedCopyWithImpl;
@useResult
$Res call({
 String name
});




}
/// @nodoc
class _$TrustState_KeyChangedCopyWithImpl<$Res>
    implements $TrustState_KeyChangedCopyWith<$Res> {
  _$TrustState_KeyChangedCopyWithImpl(this._self, this._then);

  final TrustState_KeyChanged _self;
  final $Res Function(TrustState_KeyChanged) _then;

/// Create a copy of TrustState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? name = null,}) {
  return _then(TrustState_KeyChanged(
name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class TrustState_Unverified extends TrustState {
  const TrustState_Unverified(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is TrustState_Unverified);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'TrustState.unverified()';
}


}




// dart format on
