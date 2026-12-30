// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'host_canvas.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$AidokuPathStep {





@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is AidokuPathStep);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'AidokuPathStep()';
}


}

/// @nodoc
class $AidokuPathStepCopyWith<$Res>  {
$AidokuPathStepCopyWith(AidokuPathStep _, $Res Function(AidokuPathStep) __);
}


/// Adds pattern-matching-related methods to [AidokuPathStep].
extension AidokuPathStepPatterns on AidokuPathStep {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( AidokuPathStep_MoveTo value)?  moveTo,TResult Function( AidokuPathStep_LineTo value)?  lineTo,TResult Function( AidokuPathStep_QuadTo value)?  quadTo,TResult Function( AidokuPathStep_CubicTo value)?  cubicTo,TResult Function( AidokuPathStep_Arc value)?  arc,TResult Function( AidokuPathStep_Close value)?  close,required TResult orElse(),}){
final _that = this;
switch (_that) {
case AidokuPathStep_MoveTo() when moveTo != null:
return moveTo(_that);case AidokuPathStep_LineTo() when lineTo != null:
return lineTo(_that);case AidokuPathStep_QuadTo() when quadTo != null:
return quadTo(_that);case AidokuPathStep_CubicTo() when cubicTo != null:
return cubicTo(_that);case AidokuPathStep_Arc() when arc != null:
return arc(_that);case AidokuPathStep_Close() when close != null:
return close(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( AidokuPathStep_MoveTo value)  moveTo,required TResult Function( AidokuPathStep_LineTo value)  lineTo,required TResult Function( AidokuPathStep_QuadTo value)  quadTo,required TResult Function( AidokuPathStep_CubicTo value)  cubicTo,required TResult Function( AidokuPathStep_Arc value)  arc,required TResult Function( AidokuPathStep_Close value)  close,}){
final _that = this;
switch (_that) {
case AidokuPathStep_MoveTo():
return moveTo(_that);case AidokuPathStep_LineTo():
return lineTo(_that);case AidokuPathStep_QuadTo():
return quadTo(_that);case AidokuPathStep_CubicTo():
return cubicTo(_that);case AidokuPathStep_Arc():
return arc(_that);case AidokuPathStep_Close():
return close(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( AidokuPathStep_MoveTo value)?  moveTo,TResult? Function( AidokuPathStep_LineTo value)?  lineTo,TResult? Function( AidokuPathStep_QuadTo value)?  quadTo,TResult? Function( AidokuPathStep_CubicTo value)?  cubicTo,TResult? Function( AidokuPathStep_Arc value)?  arc,TResult? Function( AidokuPathStep_Close value)?  close,}){
final _that = this;
switch (_that) {
case AidokuPathStep_MoveTo() when moveTo != null:
return moveTo(_that);case AidokuPathStep_LineTo() when lineTo != null:
return lineTo(_that);case AidokuPathStep_QuadTo() when quadTo != null:
return quadTo(_that);case AidokuPathStep_CubicTo() when cubicTo != null:
return cubicTo(_that);case AidokuPathStep_Arc() when arc != null:
return arc(_that);case AidokuPathStep_Close() when close != null:
return close(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( double field0,  double field1)?  moveTo,TResult Function( double field0,  double field1)?  lineTo,TResult Function( double field0,  double field1,  double field2,  double field3)?  quadTo,TResult Function( double field0,  double field1,  double field2,  double field3,  double field4,  double field5)?  cubicTo,TResult Function( double field0,  double field1,  double field2,  double field3,  double field4)?  arc,TResult Function()?  close,required TResult orElse(),}) {final _that = this;
switch (_that) {
case AidokuPathStep_MoveTo() when moveTo != null:
return moveTo(_that.field0,_that.field1);case AidokuPathStep_LineTo() when lineTo != null:
return lineTo(_that.field0,_that.field1);case AidokuPathStep_QuadTo() when quadTo != null:
return quadTo(_that.field0,_that.field1,_that.field2,_that.field3);case AidokuPathStep_CubicTo() when cubicTo != null:
return cubicTo(_that.field0,_that.field1,_that.field2,_that.field3,_that.field4,_that.field5);case AidokuPathStep_Arc() when arc != null:
return arc(_that.field0,_that.field1,_that.field2,_that.field3,_that.field4);case AidokuPathStep_Close() when close != null:
return close();case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( double field0,  double field1)  moveTo,required TResult Function( double field0,  double field1)  lineTo,required TResult Function( double field0,  double field1,  double field2,  double field3)  quadTo,required TResult Function( double field0,  double field1,  double field2,  double field3,  double field4,  double field5)  cubicTo,required TResult Function( double field0,  double field1,  double field2,  double field3,  double field4)  arc,required TResult Function()  close,}) {final _that = this;
switch (_that) {
case AidokuPathStep_MoveTo():
return moveTo(_that.field0,_that.field1);case AidokuPathStep_LineTo():
return lineTo(_that.field0,_that.field1);case AidokuPathStep_QuadTo():
return quadTo(_that.field0,_that.field1,_that.field2,_that.field3);case AidokuPathStep_CubicTo():
return cubicTo(_that.field0,_that.field1,_that.field2,_that.field3,_that.field4,_that.field5);case AidokuPathStep_Arc():
return arc(_that.field0,_that.field1,_that.field2,_that.field3,_that.field4);case AidokuPathStep_Close():
return close();}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( double field0,  double field1)?  moveTo,TResult? Function( double field0,  double field1)?  lineTo,TResult? Function( double field0,  double field1,  double field2,  double field3)?  quadTo,TResult? Function( double field0,  double field1,  double field2,  double field3,  double field4,  double field5)?  cubicTo,TResult? Function( double field0,  double field1,  double field2,  double field3,  double field4)?  arc,TResult? Function()?  close,}) {final _that = this;
switch (_that) {
case AidokuPathStep_MoveTo() when moveTo != null:
return moveTo(_that.field0,_that.field1);case AidokuPathStep_LineTo() when lineTo != null:
return lineTo(_that.field0,_that.field1);case AidokuPathStep_QuadTo() when quadTo != null:
return quadTo(_that.field0,_that.field1,_that.field2,_that.field3);case AidokuPathStep_CubicTo() when cubicTo != null:
return cubicTo(_that.field0,_that.field1,_that.field2,_that.field3,_that.field4,_that.field5);case AidokuPathStep_Arc() when arc != null:
return arc(_that.field0,_that.field1,_that.field2,_that.field3,_that.field4);case AidokuPathStep_Close() when close != null:
return close();case _:
  return null;

}
}

}

/// @nodoc


class AidokuPathStep_MoveTo extends AidokuPathStep {
  const AidokuPathStep_MoveTo(this.field0, this.field1): super._();
  

 final  double field0;
 final  double field1;

/// Create a copy of AidokuPathStep
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AidokuPathStep_MoveToCopyWith<AidokuPathStep_MoveTo> get copyWith => _$AidokuPathStep_MoveToCopyWithImpl<AidokuPathStep_MoveTo>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is AidokuPathStep_MoveTo&&(identical(other.field0, field0) || other.field0 == field0)&&(identical(other.field1, field1) || other.field1 == field1));
}


@override
int get hashCode {
    return Object.hash(runtimeType,field0,field1);
}

@override
String toString() {
    return 'AidokuPathStep.moveTo(field0: $field0, field1: $field1)';
}


}

/// @nodoc
abstract mixin class $AidokuPathStep_MoveToCopyWith<$Res> implements $AidokuPathStepCopyWith<$Res> {
  factory $AidokuPathStep_MoveToCopyWith(AidokuPathStep_MoveTo value, $Res Function(AidokuPathStep_MoveTo) _then) = _$AidokuPathStep_MoveToCopyWithImpl;
@useResult
$Res call({
 double field0, double field1
});




}
/// @nodoc
class _$AidokuPathStep_MoveToCopyWithImpl<$Res>
    implements $AidokuPathStep_MoveToCopyWith<$Res> {
  _$AidokuPathStep_MoveToCopyWithImpl(this._self, this._then);

  final AidokuPathStep_MoveTo _self;
  final $Res Function(AidokuPathStep_MoveTo) _then;

/// Create a copy of AidokuPathStep
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? field0 = null,Object? field1 = null,}) {
  return _then(AidokuPathStep_MoveTo(
null == field0 ? _self.field0 : field0 // ignore: cast_nullable_to_non_nullable
as double,null == field1 ? _self.field1 : field1 // ignore: cast_nullable_to_non_nullable
as double,
  ));
}


}

/// @nodoc


class AidokuPathStep_LineTo extends AidokuPathStep {
  const AidokuPathStep_LineTo(this.field0, this.field1): super._();
  

 final  double field0;
 final  double field1;

/// Create a copy of AidokuPathStep
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AidokuPathStep_LineToCopyWith<AidokuPathStep_LineTo> get copyWith => _$AidokuPathStep_LineToCopyWithImpl<AidokuPathStep_LineTo>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is AidokuPathStep_LineTo&&(identical(other.field0, field0) || other.field0 == field0)&&(identical(other.field1, field1) || other.field1 == field1));
}


@override
int get hashCode {
    return Object.hash(runtimeType,field0,field1);
}

@override
String toString() {
    return 'AidokuPathStep.lineTo(field0: $field0, field1: $field1)';
}


}

/// @nodoc
abstract mixin class $AidokuPathStep_LineToCopyWith<$Res> implements $AidokuPathStepCopyWith<$Res> {
  factory $AidokuPathStep_LineToCopyWith(AidokuPathStep_LineTo value, $Res Function(AidokuPathStep_LineTo) _then) = _$AidokuPathStep_LineToCopyWithImpl;
@useResult
$Res call({
 double field0, double field1
});




}
/// @nodoc
class _$AidokuPathStep_LineToCopyWithImpl<$Res>
    implements $AidokuPathStep_LineToCopyWith<$Res> {
  _$AidokuPathStep_LineToCopyWithImpl(this._self, this._then);

  final AidokuPathStep_LineTo _self;
  final $Res Function(AidokuPathStep_LineTo) _then;

/// Create a copy of AidokuPathStep
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? field0 = null,Object? field1 = null,}) {
  return _then(AidokuPathStep_LineTo(
null == field0 ? _self.field0 : field0 // ignore: cast_nullable_to_non_nullable
as double,null == field1 ? _self.field1 : field1 // ignore: cast_nullable_to_non_nullable
as double,
  ));
}


}

/// @nodoc


class AidokuPathStep_QuadTo extends AidokuPathStep {
  const AidokuPathStep_QuadTo(this.field0, this.field1, this.field2, this.field3): super._();
  

 final  double field0;
 final  double field1;
 final  double field2;
 final  double field3;

/// Create a copy of AidokuPathStep
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AidokuPathStep_QuadToCopyWith<AidokuPathStep_QuadTo> get copyWith => _$AidokuPathStep_QuadToCopyWithImpl<AidokuPathStep_QuadTo>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is AidokuPathStep_QuadTo&&(identical(other.field0, field0) || other.field0 == field0)&&(identical(other.field1, field1) || other.field1 == field1)&&(identical(other.field2, field2) || other.field2 == field2)&&(identical(other.field3, field3) || other.field3 == field3));
}


@override
int get hashCode {
    return Object.hash(runtimeType,field0,field1,field2,field3);
}

@override
String toString() {
    return 'AidokuPathStep.quadTo(field0: $field0, field1: $field1, field2: $field2, field3: $field3)';
}


}

/// @nodoc
abstract mixin class $AidokuPathStep_QuadToCopyWith<$Res> implements $AidokuPathStepCopyWith<$Res> {
  factory $AidokuPathStep_QuadToCopyWith(AidokuPathStep_QuadTo value, $Res Function(AidokuPathStep_QuadTo) _then) = _$AidokuPathStep_QuadToCopyWithImpl;
@useResult
$Res call({
 double field0, double field1, double field2, double field3
});




}
/// @nodoc
class _$AidokuPathStep_QuadToCopyWithImpl<$Res>
    implements $AidokuPathStep_QuadToCopyWith<$Res> {
  _$AidokuPathStep_QuadToCopyWithImpl(this._self, this._then);

  final AidokuPathStep_QuadTo _self;
  final $Res Function(AidokuPathStep_QuadTo) _then;

/// Create a copy of AidokuPathStep
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? field0 = null,Object? field1 = null,Object? field2 = null,Object? field3 = null,}) {
  return _then(AidokuPathStep_QuadTo(
null == field0 ? _self.field0 : field0 // ignore: cast_nullable_to_non_nullable
as double,null == field1 ? _self.field1 : field1 // ignore: cast_nullable_to_non_nullable
as double,null == field2 ? _self.field2 : field2 // ignore: cast_nullable_to_non_nullable
as double,null == field3 ? _self.field3 : field3 // ignore: cast_nullable_to_non_nullable
as double,
  ));
}


}

/// @nodoc


class AidokuPathStep_CubicTo extends AidokuPathStep {
  const AidokuPathStep_CubicTo(this.field0, this.field1, this.field2, this.field3, this.field4, this.field5): super._();
  

 final  double field0;
 final  double field1;
 final  double field2;
 final  double field3;
 final  double field4;
 final  double field5;

/// Create a copy of AidokuPathStep
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AidokuPathStep_CubicToCopyWith<AidokuPathStep_CubicTo> get copyWith => _$AidokuPathStep_CubicToCopyWithImpl<AidokuPathStep_CubicTo>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is AidokuPathStep_CubicTo&&(identical(other.field0, field0) || other.field0 == field0)&&(identical(other.field1, field1) || other.field1 == field1)&&(identical(other.field2, field2) || other.field2 == field2)&&(identical(other.field3, field3) || other.field3 == field3)&&(identical(other.field4, field4) || other.field4 == field4)&&(identical(other.field5, field5) || other.field5 == field5));
}


@override
int get hashCode {
    return Object.hash(runtimeType,field0,field1,field2,field3,field4,field5);
}

@override
String toString() {
    return 'AidokuPathStep.cubicTo(field0: $field0, field1: $field1, field2: $field2, field3: $field3, field4: $field4, field5: $field5)';
}


}

/// @nodoc
abstract mixin class $AidokuPathStep_CubicToCopyWith<$Res> implements $AidokuPathStepCopyWith<$Res> {
  factory $AidokuPathStep_CubicToCopyWith(AidokuPathStep_CubicTo value, $Res Function(AidokuPathStep_CubicTo) _then) = _$AidokuPathStep_CubicToCopyWithImpl;
@useResult
$Res call({
 double field0, double field1, double field2, double field3, double field4, double field5
});




}
/// @nodoc
class _$AidokuPathStep_CubicToCopyWithImpl<$Res>
    implements $AidokuPathStep_CubicToCopyWith<$Res> {
  _$AidokuPathStep_CubicToCopyWithImpl(this._self, this._then);

  final AidokuPathStep_CubicTo _self;
  final $Res Function(AidokuPathStep_CubicTo) _then;

/// Create a copy of AidokuPathStep
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? field0 = null,Object? field1 = null,Object? field2 = null,Object? field3 = null,Object? field4 = null,Object? field5 = null,}) {
  return _then(AidokuPathStep_CubicTo(
null == field0 ? _self.field0 : field0 // ignore: cast_nullable_to_non_nullable
as double,null == field1 ? _self.field1 : field1 // ignore: cast_nullable_to_non_nullable
as double,null == field2 ? _self.field2 : field2 // ignore: cast_nullable_to_non_nullable
as double,null == field3 ? _self.field3 : field3 // ignore: cast_nullable_to_non_nullable
as double,null == field4 ? _self.field4 : field4 // ignore: cast_nullable_to_non_nullable
as double,null == field5 ? _self.field5 : field5 // ignore: cast_nullable_to_non_nullable
as double,
  ));
}


}

/// @nodoc


class AidokuPathStep_Arc extends AidokuPathStep {
  const AidokuPathStep_Arc(this.field0, this.field1, this.field2, this.field3, this.field4): super._();
  

 final  double field0;
 final  double field1;
 final  double field2;
 final  double field3;
 final  double field4;

/// Create a copy of AidokuPathStep
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AidokuPathStep_ArcCopyWith<AidokuPathStep_Arc> get copyWith => _$AidokuPathStep_ArcCopyWithImpl<AidokuPathStep_Arc>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is AidokuPathStep_Arc&&(identical(other.field0, field0) || other.field0 == field0)&&(identical(other.field1, field1) || other.field1 == field1)&&(identical(other.field2, field2) || other.field2 == field2)&&(identical(other.field3, field3) || other.field3 == field3)&&(identical(other.field4, field4) || other.field4 == field4));
}


@override
int get hashCode {
    return Object.hash(runtimeType,field0,field1,field2,field3,field4);
}

@override
String toString() {
    return 'AidokuPathStep.arc(field0: $field0, field1: $field1, field2: $field2, field3: $field3, field4: $field4)';
}


}

/// @nodoc
abstract mixin class $AidokuPathStep_ArcCopyWith<$Res> implements $AidokuPathStepCopyWith<$Res> {
  factory $AidokuPathStep_ArcCopyWith(AidokuPathStep_Arc value, $Res Function(AidokuPathStep_Arc) _then) = _$AidokuPathStep_ArcCopyWithImpl;
@useResult
$Res call({
 double field0, double field1, double field2, double field3, double field4
});




}
/// @nodoc
class _$AidokuPathStep_ArcCopyWithImpl<$Res>
    implements $AidokuPathStep_ArcCopyWith<$Res> {
  _$AidokuPathStep_ArcCopyWithImpl(this._self, this._then);

  final AidokuPathStep_Arc _self;
  final $Res Function(AidokuPathStep_Arc) _then;

/// Create a copy of AidokuPathStep
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? field0 = null,Object? field1 = null,Object? field2 = null,Object? field3 = null,Object? field4 = null,}) {
  return _then(AidokuPathStep_Arc(
null == field0 ? _self.field0 : field0 // ignore: cast_nullable_to_non_nullable
as double,null == field1 ? _self.field1 : field1 // ignore: cast_nullable_to_non_nullable
as double,null == field2 ? _self.field2 : field2 // ignore: cast_nullable_to_non_nullable
as double,null == field3 ? _self.field3 : field3 // ignore: cast_nullable_to_non_nullable
as double,null == field4 ? _self.field4 : field4 // ignore: cast_nullable_to_non_nullable
as double,
  ));
}


}

/// @nodoc


class AidokuPathStep_Close extends AidokuPathStep {
  const AidokuPathStep_Close(): super._();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is AidokuPathStep_Close);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'AidokuPathStep.close()';
}


}




/// @nodoc
mixin _$AidokuShape {





@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is AidokuShape);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'AidokuShape()';
}


}

/// @nodoc
class $AidokuShapeCopyWith<$Res>  {
$AidokuShapeCopyWith(AidokuShape _, $Res Function(AidokuShape) __);
}


/// Adds pattern-matching-related methods to [AidokuShape].
extension AidokuShapePatterns on AidokuShape {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( AidokuShape_Fill value)?  fill,TResult Function( AidokuShape_Stroke value)?  stroke,TResult Function( AidokuShape_Text value)?  text,required TResult orElse(),}){
final _that = this;
switch (_that) {
case AidokuShape_Fill() when fill != null:
return fill(_that);case AidokuShape_Stroke() when stroke != null:
return stroke(_that);case AidokuShape_Text() when text != null:
return text(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( AidokuShape_Fill value)  fill,required TResult Function( AidokuShape_Stroke value)  stroke,required TResult Function( AidokuShape_Text value)  text,}){
final _that = this;
switch (_that) {
case AidokuShape_Fill():
return fill(_that);case AidokuShape_Stroke():
return stroke(_that);case AidokuShape_Text():
return text(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( AidokuShape_Fill value)?  fill,TResult? Function( AidokuShape_Stroke value)?  stroke,TResult? Function( AidokuShape_Text value)?  text,}){
final _that = this;
switch (_that) {
case AidokuShape_Fill() when fill != null:
return fill(_that);case AidokuShape_Stroke() when stroke != null:
return stroke(_that);case AidokuShape_Text() when text != null:
return text(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( List<AidokuPathStep> path)?  fill,TResult Function( List<AidokuPathStep> path,  double width,  int cap,  int join,  double miterLimit,  Float64List dashes,  double dashOffset)?  stroke,TResult Function( String text,  double size,  double x,  double y,  AidokuFont font)?  text,required TResult orElse(),}) {final _that = this;
switch (_that) {
case AidokuShape_Fill() when fill != null:
return fill(_that.path);case AidokuShape_Stroke() when stroke != null:
return stroke(_that.path,_that.width,_that.cap,_that.join,_that.miterLimit,_that.dashes,_that.dashOffset);case AidokuShape_Text() when text != null:
return text(_that.text,_that.size,_that.x,_that.y,_that.font);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( List<AidokuPathStep> path)  fill,required TResult Function( List<AidokuPathStep> path,  double width,  int cap,  int join,  double miterLimit,  Float64List dashes,  double dashOffset)  stroke,required TResult Function( String text,  double size,  double x,  double y,  AidokuFont font)  text,}) {final _that = this;
switch (_that) {
case AidokuShape_Fill():
return fill(_that.path);case AidokuShape_Stroke():
return stroke(_that.path,_that.width,_that.cap,_that.join,_that.miterLimit,_that.dashes,_that.dashOffset);case AidokuShape_Text():
return text(_that.text,_that.size,_that.x,_that.y,_that.font);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( List<AidokuPathStep> path)?  fill,TResult? Function( List<AidokuPathStep> path,  double width,  int cap,  int join,  double miterLimit,  Float64List dashes,  double dashOffset)?  stroke,TResult? Function( String text,  double size,  double x,  double y,  AidokuFont font)?  text,}) {final _that = this;
switch (_that) {
case AidokuShape_Fill() when fill != null:
return fill(_that.path);case AidokuShape_Stroke() when stroke != null:
return stroke(_that.path,_that.width,_that.cap,_that.join,_that.miterLimit,_that.dashes,_that.dashOffset);case AidokuShape_Text() when text != null:
return text(_that.text,_that.size,_that.x,_that.y,_that.font);case _:
  return null;

}
}

}

/// @nodoc


class AidokuShape_Fill extends AidokuShape {
  const AidokuShape_Fill({required  List<AidokuPathStep> path}): _path = path,super._();
  

 final  List<AidokuPathStep> _path;
 List<AidokuPathStep> get path {
  if (_path is EqualUnmodifiableListView) return _path;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_path);
}


/// Create a copy of AidokuShape
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AidokuShape_FillCopyWith<AidokuShape_Fill> get copyWith => _$AidokuShape_FillCopyWithImpl<AidokuShape_Fill>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is AidokuShape_Fill&&const DeepCollectionEquality().equals(other.path, _path));
}


@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(_path));
}

@override
String toString() {
    return 'AidokuShape.fill(path: $path)';
}


}

/// @nodoc
abstract mixin class $AidokuShape_FillCopyWith<$Res> implements $AidokuShapeCopyWith<$Res> {
  factory $AidokuShape_FillCopyWith(AidokuShape_Fill value, $Res Function(AidokuShape_Fill) _then) = _$AidokuShape_FillCopyWithImpl;
@useResult
$Res call({
 List<AidokuPathStep> path
});




}
/// @nodoc
class _$AidokuShape_FillCopyWithImpl<$Res>
    implements $AidokuShape_FillCopyWith<$Res> {
  _$AidokuShape_FillCopyWithImpl(this._self, this._then);

  final AidokuShape_Fill _self;
  final $Res Function(AidokuShape_Fill) _then;

/// Create a copy of AidokuShape
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? path = null,}) {
  return _then(AidokuShape_Fill(
path: null == path ? _self._path : path // ignore: cast_nullable_to_non_nullable
as List<AidokuPathStep>,
  ));
}


}

/// @nodoc


class AidokuShape_Stroke extends AidokuShape {
  const AidokuShape_Stroke({required  List<AidokuPathStep> path, required this.width, required this.cap, required this.join, required this.miterLimit, required this.dashes, required this.dashOffset}): _path = path,super._();
  

 final  List<AidokuPathStep> _path;
 List<AidokuPathStep> get path {
  if (_path is EqualUnmodifiableListView) return _path;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_path);
}

 final  double width;
 final  int cap;
 final  int join;
 final  double miterLimit;
 final  Float64List dashes;
 final  double dashOffset;

/// Create a copy of AidokuShape
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AidokuShape_StrokeCopyWith<AidokuShape_Stroke> get copyWith => _$AidokuShape_StrokeCopyWithImpl<AidokuShape_Stroke>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is AidokuShape_Stroke&&const DeepCollectionEquality().equals(other.path, _path)&&(identical(other.width, width) || other.width == width)&&(identical(other.cap, cap) || other.cap == cap)&&(identical(other.join, join) || other.join == join)&&(identical(other.miterLimit, miterLimit) || other.miterLimit == miterLimit)&&const DeepCollectionEquality().equals(other.dashes, dashes)&&(identical(other.dashOffset, dashOffset) || other.dashOffset == dashOffset));
}


@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(_path),width,cap,join,miterLimit,const DeepCollectionEquality().hash(dashes),dashOffset);
}

@override
String toString() {
    return 'AidokuShape.stroke(path: $path, width: $width, cap: $cap, join: $join, miterLimit: $miterLimit, dashes: $dashes, dashOffset: $dashOffset)';
}


}

/// @nodoc
abstract mixin class $AidokuShape_StrokeCopyWith<$Res> implements $AidokuShapeCopyWith<$Res> {
  factory $AidokuShape_StrokeCopyWith(AidokuShape_Stroke value, $Res Function(AidokuShape_Stroke) _then) = _$AidokuShape_StrokeCopyWithImpl;
@useResult
$Res call({
 List<AidokuPathStep> path, double width, int cap, int join, double miterLimit, Float64List dashes, double dashOffset
});




}
/// @nodoc
class _$AidokuShape_StrokeCopyWithImpl<$Res>
    implements $AidokuShape_StrokeCopyWith<$Res> {
  _$AidokuShape_StrokeCopyWithImpl(this._self, this._then);

  final AidokuShape_Stroke _self;
  final $Res Function(AidokuShape_Stroke) _then;

/// Create a copy of AidokuShape
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? path = null,Object? width = null,Object? cap = null,Object? join = null,Object? miterLimit = null,Object? dashes = null,Object? dashOffset = null,}) {
  return _then(AidokuShape_Stroke(
path: null == path ? _self._path : path // ignore: cast_nullable_to_non_nullable
as List<AidokuPathStep>,width: null == width ? _self.width : width // ignore: cast_nullable_to_non_nullable
as double,cap: null == cap ? _self.cap : cap // ignore: cast_nullable_to_non_nullable
as int,join: null == join ? _self.join : join // ignore: cast_nullable_to_non_nullable
as int,miterLimit: null == miterLimit ? _self.miterLimit : miterLimit // ignore: cast_nullable_to_non_nullable
as double,dashes: null == dashes ? _self.dashes : dashes // ignore: cast_nullable_to_non_nullable
as Float64List,dashOffset: null == dashOffset ? _self.dashOffset : dashOffset // ignore: cast_nullable_to_non_nullable
as double,
  ));
}


}

/// @nodoc


class AidokuShape_Text extends AidokuShape {
  const AidokuShape_Text({required this.text, required this.size, required this.x, required this.y, required this.font}): super._();
  

 final  String text;
 final  double size;
 final  double x;
 final  double y;
 final  AidokuFont font;

/// Create a copy of AidokuShape
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AidokuShape_TextCopyWith<AidokuShape_Text> get copyWith => _$AidokuShape_TextCopyWithImpl<AidokuShape_Text>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is AidokuShape_Text&&(identical(other.text, text) || other.text == text)&&(identical(other.size, size) || other.size == size)&&(identical(other.x, x) || other.x == x)&&(identical(other.y, y) || other.y == y)&&(identical(other.font, font) || other.font == font));
}


@override
int get hashCode {
    return Object.hash(runtimeType,text,size,x,y,font);
}

@override
String toString() {
    return 'AidokuShape.text(text: $text, size: $size, x: $x, y: $y, font: $font)';
}


}

/// @nodoc
abstract mixin class $AidokuShape_TextCopyWith<$Res> implements $AidokuShapeCopyWith<$Res> {
  factory $AidokuShape_TextCopyWith(AidokuShape_Text value, $Res Function(AidokuShape_Text) _then) = _$AidokuShape_TextCopyWithImpl;
@useResult
$Res call({
 String text, double size, double x, double y, AidokuFont font
});




}
/// @nodoc
class _$AidokuShape_TextCopyWithImpl<$Res>
    implements $AidokuShape_TextCopyWith<$Res> {
  _$AidokuShape_TextCopyWithImpl(this._self, this._then);

  final AidokuShape_Text _self;
  final $Res Function(AidokuShape_Text) _then;

/// Create a copy of AidokuShape
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? text = null,Object? size = null,Object? x = null,Object? y = null,Object? font = null,}) {
  return _then(AidokuShape_Text(
text: null == text ? _self.text : text // ignore: cast_nullable_to_non_nullable
as String,size: null == size ? _self.size : size // ignore: cast_nullable_to_non_nullable
as double,x: null == x ? _self.x : x // ignore: cast_nullable_to_non_nullable
as double,y: null == y ? _self.y : y // ignore: cast_nullable_to_non_nullable
as double,font: null == font ? _self.font : font // ignore: cast_nullable_to_non_nullable
as AidokuFont,
  ));
}


}

// dart format on
