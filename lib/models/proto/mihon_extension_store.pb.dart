// This is a generated file - do not edit.
//
// Generated from mihon_extension_store.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:fixnum/fixnum.dart' as $fixnum;
import 'package:protobuf/protobuf.dart' as $pb;

export 'package:protobuf/protobuf.dart' show GeneratedMessageGenericExtensions;

class ExtensionStoreContact extends $pb.GeneratedMessage {
  factory ExtensionStoreContact({
    $core.String? website,
    $core.String? discord,
  }) {
    final result = ExtensionStoreContact._();
    if (website != null) result.website = website;
    if (discord != null) result.discord = discord;
    return result;
  }

  ExtensionStoreContact._();

  factory ExtensionStoreContact.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ExtensionStoreContact()..mergeFromBuffer(data, registry);
  factory ExtensionStoreContact.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ExtensionStoreContact()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ExtensionStoreContact',
      createEmptyInstance: ExtensionStoreContact.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'website')
    ..aOS(2, _omitFieldNames ? '' : 'discord')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ExtensionStoreContact clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ExtensionStoreContact copyWith(
          void Function(ExtensionStoreContact) updates) =>
      super.copyWith((message) => updates(message as ExtensionStoreContact))
          as ExtensionStoreContact;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated(
      'Use ExtensionStoreContact() / ExtensionStoreContact.new instead')
  static ExtensionStoreContact create() => ExtensionStoreContact._();
  static $pb.GeneratedMessage $_createMessage() => ExtensionStoreContact._();
  @$core.override
  ExtensionStoreContact createEmptyInstance() => ExtensionStoreContact._();
  @$core.pragma('dart2js:noInline')
  static ExtensionStoreContact getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ExtensionStoreContact>(
          ExtensionStoreContact.$_createMessage);
  static ExtensionStoreContact? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get website => $_getSZ(0);
  @$pb.TagNumber(1)
  set website($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasWebsite() => $_has(0);
  @$pb.TagNumber(1)
  void clearWebsite() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get discord => $_getSZ(1);
  @$pb.TagNumber(2)
  set discord($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasDiscord() => $_has(1);
  @$pb.TagNumber(2)
  void clearDiscord() => $_clearField(2);
}

class ExtensionStoreResources extends $pb.GeneratedMessage {
  factory ExtensionStoreResources({
    $core.String? apkUrl,
    $core.String? iconUrl,
  }) {
    final result = ExtensionStoreResources._();
    if (apkUrl != null) result.apkUrl = apkUrl;
    if (iconUrl != null) result.iconUrl = iconUrl;
    return result;
  }

  ExtensionStoreResources._();

  factory ExtensionStoreResources.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ExtensionStoreResources()..mergeFromBuffer(data, registry);
  factory ExtensionStoreResources.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ExtensionStoreResources()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ExtensionStoreResources',
      createEmptyInstance: ExtensionStoreResources.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'apkUrl', protoName: 'apkUrl')
    ..aOS(2, _omitFieldNames ? '' : 'iconUrl', protoName: 'iconUrl')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ExtensionStoreResources clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ExtensionStoreResources copyWith(
          void Function(ExtensionStoreResources) updates) =>
      super.copyWith((message) => updates(message as ExtensionStoreResources))
          as ExtensionStoreResources;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated(
      'Use ExtensionStoreResources() / ExtensionStoreResources.new instead')
  static ExtensionStoreResources create() => ExtensionStoreResources._();
  static $pb.GeneratedMessage $_createMessage() => ExtensionStoreResources._();
  @$core.override
  ExtensionStoreResources createEmptyInstance() => ExtensionStoreResources._();
  @$core.pragma('dart2js:noInline')
  static ExtensionStoreResources getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ExtensionStoreResources>(
          ExtensionStoreResources.$_createMessage);
  static ExtensionStoreResources? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get apkUrl => $_getSZ(0);
  @$pb.TagNumber(1)
  set apkUrl($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasApkUrl() => $_has(0);
  @$pb.TagNumber(1)
  void clearApkUrl() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get iconUrl => $_getSZ(1);
  @$pb.TagNumber(2)
  set iconUrl($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasIconUrl() => $_has(1);
  @$pb.TagNumber(2)
  void clearIconUrl() => $_clearField(2);
}

class ExtensionStoreSource extends $pb.GeneratedMessage {
  factory ExtensionStoreSource({
    $fixnum.Int64? id,
    $core.String? name,
    $core.String? language,
    $core.String? homeUrl,
    $core.Iterable<$core.String>? mirrorUrls,
    $core.String? message,
  }) {
    final result = ExtensionStoreSource._();
    if (id != null) result.id = id;
    if (name != null) result.name = name;
    if (language != null) result.language = language;
    if (homeUrl != null) result.homeUrl = homeUrl;
    if (mirrorUrls != null) result.mirrorUrls.addAll(mirrorUrls);
    if (message != null) result.message = message;
    return result;
  }

  ExtensionStoreSource._();

  factory ExtensionStoreSource.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ExtensionStoreSource()..mergeFromBuffer(data, registry);
  factory ExtensionStoreSource.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ExtensionStoreSource()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ExtensionStoreSource',
      createEmptyInstance: ExtensionStoreSource.$_createMessage)
    ..aInt64(1, _omitFieldNames ? '' : 'id')
    ..aOS(2, _omitFieldNames ? '' : 'name')
    ..aOS(3, _omitFieldNames ? '' : 'language')
    ..aOS(4, _omitFieldNames ? '' : 'homeUrl', protoName: 'homeUrl')
    ..pPS(5, _omitFieldNames ? '' : 'mirrorUrls', protoName: 'mirrorUrls')
    ..aOS(7, _omitFieldNames ? '' : 'message')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ExtensionStoreSource clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ExtensionStoreSource copyWith(void Function(ExtensionStoreSource) updates) =>
      super.copyWith((message) => updates(message as ExtensionStoreSource))
          as ExtensionStoreSource;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated(
      'Use ExtensionStoreSource() / ExtensionStoreSource.new instead')
  static ExtensionStoreSource create() => ExtensionStoreSource._();
  static $pb.GeneratedMessage $_createMessage() => ExtensionStoreSource._();
  @$core.override
  ExtensionStoreSource createEmptyInstance() => ExtensionStoreSource._();
  @$core.pragma('dart2js:noInline')
  static ExtensionStoreSource getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ExtensionStoreSource>(
          ExtensionStoreSource.$_createMessage);
  static ExtensionStoreSource? _defaultInstance;

  @$pb.TagNumber(1)
  $fixnum.Int64 get id => $_getI64(0);
  @$pb.TagNumber(1)
  set id($fixnum.Int64 value) => $_setInt64(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get name => $_getSZ(1);
  @$pb.TagNumber(2)
  set name($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasName() => $_has(1);
  @$pb.TagNumber(2)
  void clearName() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get language => $_getSZ(2);
  @$pb.TagNumber(3)
  set language($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasLanguage() => $_has(2);
  @$pb.TagNumber(3)
  void clearLanguage() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get homeUrl => $_getSZ(3);
  @$pb.TagNumber(4)
  set homeUrl($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasHomeUrl() => $_has(3);
  @$pb.TagNumber(4)
  void clearHomeUrl() => $_clearField(4);

  @$pb.TagNumber(5)
  $pb.PbList<$core.String> get mirrorUrls => $_getList(4);

  @$pb.TagNumber(7)
  $core.String get message => $_getSZ(5);
  @$pb.TagNumber(7)
  set message($core.String value) => $_setString(5, value);
  @$pb.TagNumber(7)
  $core.bool hasMessage() => $_has(5);
  @$pb.TagNumber(7)
  void clearMessage() => $_clearField(7);
}

class ExtensionStoreItem extends $pb.GeneratedMessage {
  factory ExtensionStoreItem({
    $core.String? name,
    $core.String? packageName,
    ExtensionStoreResources? resources,
    $core.String? extensionLib,
    $fixnum.Int64? versionCode,
    $core.String? versionName,
    $core.int? contentWarning,
    $core.Iterable<ExtensionStoreSource>? sources,
  }) {
    final result = ExtensionStoreItem._();
    if (name != null) result.name = name;
    if (packageName != null) result.packageName = packageName;
    if (resources != null) result.resources = resources;
    if (extensionLib != null) result.extensionLib = extensionLib;
    if (versionCode != null) result.versionCode = versionCode;
    if (versionName != null) result.versionName = versionName;
    if (contentWarning != null) result.contentWarning = contentWarning;
    if (sources != null) result.sources.addAll(sources);
    return result;
  }

  ExtensionStoreItem._();

  factory ExtensionStoreItem.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ExtensionStoreItem()..mergeFromBuffer(data, registry);
  factory ExtensionStoreItem.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ExtensionStoreItem()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ExtensionStoreItem',
      createEmptyInstance: ExtensionStoreItem.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'name')
    ..aOS(2, _omitFieldNames ? '' : 'packageName', protoName: 'packageName')
    ..aOM<ExtensionStoreResources>(3, _omitFieldNames ? '' : 'resources',
        subBuilder: ExtensionStoreResources.$_createMessage)
    ..aOS(4, _omitFieldNames ? '' : 'extensionLib', protoName: 'extensionLib')
    ..aInt64(5, _omitFieldNames ? '' : 'versionCode', protoName: 'versionCode')
    ..aOS(6, _omitFieldNames ? '' : 'versionName', protoName: 'versionName')
    ..aI(7, _omitFieldNames ? '' : 'contentWarning',
        protoName: 'contentWarning')
    ..pPM<ExtensionStoreSource>(8, _omitFieldNames ? '' : 'sources',
        subBuilder: ExtensionStoreSource.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ExtensionStoreItem clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ExtensionStoreItem copyWith(void Function(ExtensionStoreItem) updates) =>
      super.copyWith((message) => updates(message as ExtensionStoreItem))
          as ExtensionStoreItem;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use ExtensionStoreItem() / ExtensionStoreItem.new instead')
  static ExtensionStoreItem create() => ExtensionStoreItem._();
  static $pb.GeneratedMessage $_createMessage() => ExtensionStoreItem._();
  @$core.override
  ExtensionStoreItem createEmptyInstance() => ExtensionStoreItem._();
  @$core.pragma('dart2js:noInline')
  static ExtensionStoreItem getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ExtensionStoreItem>(
          ExtensionStoreItem.$_createMessage);
  static ExtensionStoreItem? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get name => $_getSZ(0);
  @$pb.TagNumber(1)
  set name($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasName() => $_has(0);
  @$pb.TagNumber(1)
  void clearName() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get packageName => $_getSZ(1);
  @$pb.TagNumber(2)
  set packageName($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasPackageName() => $_has(1);
  @$pb.TagNumber(2)
  void clearPackageName() => $_clearField(2);

  @$pb.TagNumber(3)
  ExtensionStoreResources get resources => $_getN(2);
  @$pb.TagNumber(3)
  set resources(ExtensionStoreResources value) => $_setField(3, value);
  @$pb.TagNumber(3)
  $core.bool hasResources() => $_has(2);
  @$pb.TagNumber(3)
  void clearResources() => $_clearField(3);
  @$pb.TagNumber(3)
  ExtensionStoreResources ensureResources() => $_ensure(2);

  @$pb.TagNumber(4)
  $core.String get extensionLib => $_getSZ(3);
  @$pb.TagNumber(4)
  set extensionLib($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasExtensionLib() => $_has(3);
  @$pb.TagNumber(4)
  void clearExtensionLib() => $_clearField(4);

  @$pb.TagNumber(5)
  $fixnum.Int64 get versionCode => $_getI64(4);
  @$pb.TagNumber(5)
  set versionCode($fixnum.Int64 value) => $_setInt64(4, value);
  @$pb.TagNumber(5)
  $core.bool hasVersionCode() => $_has(4);
  @$pb.TagNumber(5)
  void clearVersionCode() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get versionName => $_getSZ(5);
  @$pb.TagNumber(6)
  set versionName($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasVersionName() => $_has(5);
  @$pb.TagNumber(6)
  void clearVersionName() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.int get contentWarning => $_getIZ(6);
  @$pb.TagNumber(7)
  set contentWarning($core.int value) => $_setSignedInt32(6, value);
  @$pb.TagNumber(7)
  $core.bool hasContentWarning() => $_has(6);
  @$pb.TagNumber(7)
  void clearContentWarning() => $_clearField(7);

  @$pb.TagNumber(8)
  $pb.PbList<ExtensionStoreSource> get sources => $_getList(7);
}

class ExtensionStoreExtensionList extends $pb.GeneratedMessage {
  factory ExtensionStoreExtensionList({
    $core.Iterable<ExtensionStoreItem>? extensions,
  }) {
    final result = ExtensionStoreExtensionList._();
    if (extensions != null) result.extensions.addAll(extensions);
    return result;
  }

  ExtensionStoreExtensionList._();

  factory ExtensionStoreExtensionList.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ExtensionStoreExtensionList()..mergeFromBuffer(data, registry);
  factory ExtensionStoreExtensionList.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ExtensionStoreExtensionList()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ExtensionStoreExtensionList',
      createEmptyInstance: ExtensionStoreExtensionList.$_createMessage)
    ..pPM<ExtensionStoreItem>(1, _omitFieldNames ? '' : 'extensions',
        subBuilder: ExtensionStoreItem.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ExtensionStoreExtensionList clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ExtensionStoreExtensionList copyWith(
          void Function(ExtensionStoreExtensionList) updates) =>
      super.copyWith(
              (message) => updates(message as ExtensionStoreExtensionList))
          as ExtensionStoreExtensionList;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated(
      'Use ExtensionStoreExtensionList() / ExtensionStoreExtensionList.new instead')
  static ExtensionStoreExtensionList create() =>
      ExtensionStoreExtensionList._();
  static $pb.GeneratedMessage $_createMessage() =>
      ExtensionStoreExtensionList._();
  @$core.override
  ExtensionStoreExtensionList createEmptyInstance() =>
      ExtensionStoreExtensionList._();
  @$core.pragma('dart2js:noInline')
  static ExtensionStoreExtensionList getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ExtensionStoreExtensionList>(
          ExtensionStoreExtensionList.$_createMessage);
  static ExtensionStoreExtensionList? _defaultInstance;

  @$pb.TagNumber(1)
  $pb.PbList<ExtensionStoreItem> get extensions => $_getList(0);
}

class NetworkExtensionStore extends $pb.GeneratedMessage {
  factory NetworkExtensionStore({
    $core.String? name,
    $core.String? badgeLabel,
    $core.String? signingKey,
    ExtensionStoreContact? contact,
    ExtensionStoreExtensionList? extensionList,
    $core.String? extensionListUrl,
  }) {
    final result = NetworkExtensionStore._();
    if (name != null) result.name = name;
    if (badgeLabel != null) result.badgeLabel = badgeLabel;
    if (signingKey != null) result.signingKey = signingKey;
    if (contact != null) result.contact = contact;
    if (extensionList != null) result.extensionList = extensionList;
    if (extensionListUrl != null) result.extensionListUrl = extensionListUrl;
    return result;
  }

  NetworkExtensionStore._();

  factory NetworkExtensionStore.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      NetworkExtensionStore()..mergeFromBuffer(data, registry);
  factory NetworkExtensionStore.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      NetworkExtensionStore()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'NetworkExtensionStore',
      createEmptyInstance: NetworkExtensionStore.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'name')
    ..aOS(2, _omitFieldNames ? '' : 'badgeLabel', protoName: 'badgeLabel')
    ..aOS(3, _omitFieldNames ? '' : 'signingKey', protoName: 'signingKey')
    ..aOM<ExtensionStoreContact>(4, _omitFieldNames ? '' : 'contact',
        subBuilder: ExtensionStoreContact.$_createMessage)
    ..aOM<ExtensionStoreExtensionList>(
        101, _omitFieldNames ? '' : 'extensionList',
        protoName: 'extensionList',
        subBuilder: ExtensionStoreExtensionList.$_createMessage)
    ..aOS(102, _omitFieldNames ? '' : 'extensionListUrl',
        protoName: 'extensionListUrl')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  NetworkExtensionStore clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  NetworkExtensionStore copyWith(
          void Function(NetworkExtensionStore) updates) =>
      super.copyWith((message) => updates(message as NetworkExtensionStore))
          as NetworkExtensionStore;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated(
      'Use NetworkExtensionStore() / NetworkExtensionStore.new instead')
  static NetworkExtensionStore create() => NetworkExtensionStore._();
  static $pb.GeneratedMessage $_createMessage() => NetworkExtensionStore._();
  @$core.override
  NetworkExtensionStore createEmptyInstance() => NetworkExtensionStore._();
  @$core.pragma('dart2js:noInline')
  static NetworkExtensionStore getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<NetworkExtensionStore>(
          NetworkExtensionStore.$_createMessage);
  static NetworkExtensionStore? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get name => $_getSZ(0);
  @$pb.TagNumber(1)
  set name($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasName() => $_has(0);
  @$pb.TagNumber(1)
  void clearName() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get badgeLabel => $_getSZ(1);
  @$pb.TagNumber(2)
  set badgeLabel($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasBadgeLabel() => $_has(1);
  @$pb.TagNumber(2)
  void clearBadgeLabel() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get signingKey => $_getSZ(2);
  @$pb.TagNumber(3)
  set signingKey($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasSigningKey() => $_has(2);
  @$pb.TagNumber(3)
  void clearSigningKey() => $_clearField(3);

  @$pb.TagNumber(4)
  ExtensionStoreContact get contact => $_getN(3);
  @$pb.TagNumber(4)
  set contact(ExtensionStoreContact value) => $_setField(4, value);
  @$pb.TagNumber(4)
  $core.bool hasContact() => $_has(3);
  @$pb.TagNumber(4)
  void clearContact() => $_clearField(4);
  @$pb.TagNumber(4)
  ExtensionStoreContact ensureContact() => $_ensure(3);

  @$pb.TagNumber(101)
  ExtensionStoreExtensionList get extensionList => $_getN(4);
  @$pb.TagNumber(101)
  set extensionList(ExtensionStoreExtensionList value) =>
      $_setField(101, value);
  @$pb.TagNumber(101)
  $core.bool hasExtensionList() => $_has(4);
  @$pb.TagNumber(101)
  void clearExtensionList() => $_clearField(101);
  @$pb.TagNumber(101)
  ExtensionStoreExtensionList ensureExtensionList() => $_ensure(4);

  @$pb.TagNumber(102)
  $core.String get extensionListUrl => $_getSZ(5);
  @$pb.TagNumber(102)
  set extensionListUrl($core.String value) => $_setString(5, value);
  @$pb.TagNumber(102)
  $core.bool hasExtensionListUrl() => $_has(5);
  @$pb.TagNumber(102)
  void clearExtensionListUrl() => $_clearField(102);
}

const $core.bool _omitFieldNames =
    $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames =
    $core.bool.fromEnvironment('protobuf.omit_message_names');
