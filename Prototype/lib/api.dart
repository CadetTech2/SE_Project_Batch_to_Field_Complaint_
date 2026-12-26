import 'dart:convert';
import 'package:http/http.dart' as http;
class Api {
 static const defaultBase=String.fromEnvironment('API_URL',defaultValue:'http://127.0.0.1:8088');
 String baseUrl=defaultBase;
 String token='';
 Future<dynamic> request(String path,{Map<String,dynamic>? body}) async {
  try {
   final cleanBase=baseUrl.trim().replaceAll(RegExp(r'/+$'),'');
   final uri=Uri.parse('$cleanBase$path');
   final headers={'Content-Type':'application/json',if(token.isNotEmpty)'Authorization':'Bearer $token'};
   final r=await (body==null?http.get(uri,headers:headers):http.post(uri,headers:headers,body:jsonEncode(body))).timeout(const Duration(seconds:25));
   final data=jsonDecode(r.body) as Map<String,dynamic>;
   if(r.statusCode>=400)throw ApiException(data['error']?.toString()??'Request failed',r.statusCode);
   return data['result'];
  } on ApiException {rethrow;} catch(_){throw ApiException('Cannot reach local API. Check server and API_URL.',0);}
 }
}
class ApiException implements Exception{
 final String message;final int status;
 ApiException(this.message,this.status);
 @override String toString()=>message;
}
