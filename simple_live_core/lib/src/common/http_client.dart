import 'dart:async';

import 'package:simple_live_core/src/common/core_error.dart';
import 'package:dio/dio.dart';

import 'custom_interceptor.dart';
class HttpClient {
  static HttpClient? _httpUtil;

  static HttpClient get instance {
    _httpUtil ??= HttpClient();
    return _httpUtil!;
  }

  late Dio dio;
  HttpClient() {
    dio = Dio(
      BaseOptions(
        connectTimeout: Duration(seconds: 20),
        receiveTimeout: Duration(seconds: 20),
        sendTimeout: Duration(seconds: 20),
      ),
    );
    dio.interceptors.add(CustomInterceptor());
  }

  Future<T> _withTimeout<T>(
    Future<T> Function(CancelToken? cancelToken) request, {
    CancelToken? cancel,
    Duration? timeout,
  }) async {
    if (timeout == null) {
      return await request(cancel);
    }
    final effectiveCancel = cancel ?? CancelToken();
    try {
      return await request(effectiveCancel).timeout(
        timeout,
        onTimeout: () {
          if (!effectiveCancel.isCancelled) {
            effectiveCancel.cancel('Request timeout after ${timeout.inMilliseconds}ms');
          }
          throw TimeoutException('Request timeout', timeout);
        },
      );
    } on TimeoutException {
      throw CoreError("请求超时");
    }
  }

  /// Get请求，返回String
  /// * [url] 请求链接
  /// * [queryParameters] 请求参数
  /// * [cancel] 任务取消Token
  /// * [timeout] 单次请求超时覆盖
  Future<String> getText(
    String url, {
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? header,
    CancelToken? cancel,
    Duration? timeout,
  }) async {
    try {
      queryParameters ??= {};
      header ??= {};
      var result = await _withTimeout(
        (token) => dio.get(
          url,
          queryParameters: queryParameters,
          options: Options(
            responseType: ResponseType.plain,
            headers: header,
            receiveTimeout: timeout,
            sendTimeout: timeout,
          ),
          cancelToken: token,
        ),
        cancel: cancel,
        timeout: timeout,
      );
      return result.data;
    } on CoreError {
      rethrow;
    } catch (e) {
      if (e is DioException && e.type == DioExceptionType.badResponse) {
        throw CoreError(e.message ?? "",
            statusCode: e.response?.statusCode ?? 0);
      } else {
        throw CoreError("发送GET请求失败");
      }
    }
  }

  /// Get请求，返回Map
  /// * [url] 请求链接
  /// * [queryParameters] 请求参数
  /// * [cancel] 任务取消Token
  /// * [timeout] 单次请求超时覆盖
  Future<dynamic> getJson(
    String url, {
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? header,
    CancelToken? cancel,
    Duration? timeout,
  }) async {
    try {
      queryParameters ??= {};
      header ??= {};
      var result = await _withTimeout(
        (token) => dio.get(
          url,
          queryParameters: queryParameters,
          options: Options(
            responseType: ResponseType.json,
            headers: header,
            receiveTimeout: timeout,
            sendTimeout: timeout,
          ),
          cancelToken: token,
        ),
        cancel: cancel,
        timeout: timeout,
      );
      return result.data;
    } on CoreError {
      rethrow;
    } catch (e) {
      if (e is DioException && e.type == DioExceptionType.badResponse) {
        throw CoreError(e.message ?? "",
            statusCode: e.response?.statusCode ?? 0);
      } else {
        throw CoreError("发送GET请求失败");
      }
    }
  }
  /// Post请求，返回Map
  /// * [url] 请求链接
  /// * [queryParameters] 请求参数
  /// * [data] 内容
  /// * [cancel] 任务取消Token
  /// * [timeout] 单次请求超时覆盖
  Future<dynamic> postJson(
    String url, {
    Map<String, dynamic>? queryParameters,
    dynamic data,
    Map<String, dynamic>? header,
    bool formUrlEncoded = false,
    CancelToken? cancel,
    Duration? timeout,
  }) async {
    try {
      queryParameters ??= {};
      header ??= {};
      data ??= {};
      var result = await _withTimeout(
        (token) => dio.post(
          url,
          queryParameters: queryParameters,
          data: data,
          options: Options(
            responseType: ResponseType.json,
            headers: header,
            contentType:
                formUrlEncoded ? Headers.formUrlEncodedContentType : null,
            receiveTimeout: timeout,
            sendTimeout: timeout,
          ),
          cancelToken: token,
        ),
        cancel: cancel,
        timeout: timeout,
      );
      return result.data;
    } on CoreError {
      rethrow;
    } catch (e) {
      if (e is DioException && e.type == DioExceptionType.badResponse) {
        throw CoreError(e.message ?? "",
            statusCode: e.response?.statusCode ?? 0);
      } else {
        throw CoreError("发送POST请求失败");
      }
    }
  }

  /// Head请求，返回Response
  /// * [url] 请求链接
  /// * [queryParameters] 请求参数
  /// * [cancel] 任务取消Token
  /// * [timeout] 单次请求超时覆盖
  Future<Response> head(
    String url, {
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? header,
    CancelToken? cancel,
    Duration? timeout,
  }) async {
    try {
      queryParameters ??= {};
      header ??= {};
      var result = await _withTimeout(
        (token) => dio.head(
          url,
          queryParameters: queryParameters,
          options: Options(
            headers: header,
            receiveDataWhenStatusError: true,
            receiveTimeout: timeout,
            sendTimeout: timeout,
          ),
          cancelToken: token,
        ),
        cancel: cancel,
        timeout: timeout,
      );
      return result;
    } on CoreError {
      rethrow;
    } catch (e) {
      if (e is DioException && e.type == DioExceptionType.badResponse) {
        //throw CoreError(e.message, statusCode: e.response?.statusCode ?? 0);
        return e.response!;
      } else {
        throw CoreError("发送HEAD请求失败");
      }
    }
  }
  /// get请求，返回Response
  /// * [url] 请求链接
  /// * [queryParameters] 请求参数
  /// * [cancel] 任务取消Token
  /// * [followRedirects] 是否允许跳转
  Future<Response<T>> getResponse<T>(
      String url, {
        Map<String, dynamic>? queryParameters,
        Map<String, dynamic>? header,
        bool? followRedirects,
        CancelToken? cancel,
        ResponseType responseType = ResponseType.plain,
      }) async {
    try {
      return await dio.get<T>(
        url,
        queryParameters: queryParameters,
        options: Options(
          followRedirects: followRedirects,
          responseType: responseType,
          headers: header,
          validateStatus: (s) => s != null && s >= 200 && s < 400,
        ),
        cancelToken: cancel,
      );
    } catch (e) {
      if (e is DioException && e.type == DioExceptionType.badResponse) {
        throw CoreError(e.message ?? "", statusCode: e.response?.statusCode ?? 0);
      } else {
        throw CoreError("发送GET请求失败");
      }
    }
  }
}
