import '../common/database_contract_validation.dart';
import '../collections/collections_service.dart';

/// A server document version observed by an interactive transaction.
/// A null version records that the document did not exist at read time.
class DatabaseTransactionReadDependency {
  final String collectionCode;
  final String documentId;
  final int? expectedVersion;

  DatabaseTransactionReadDependency({
    required String collectionCode,
    required String documentId,
    required this.expectedVersion,
  }) : collectionCode = CollectionsService.normalizeCollectionCode(
         collectionCode,
       ),
       documentId = DatabaseContractValidation.normalizeGuid(
         documentId,
         'documentId',
       ) {
    if (expectedVersion != null &&
        (expectedVersion! < 1 || expectedVersion! >= 0x7fffffff)) {
      throw ArgumentError.value(
        expectedVersion,
        'expectedVersion',
        'Must be null or a positive 32-bit version.',
      );
    }
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'collectionCode': collectionCode,
    'documentId': documentId,
    'expectedVersion': expectedVersion,
  };
}
