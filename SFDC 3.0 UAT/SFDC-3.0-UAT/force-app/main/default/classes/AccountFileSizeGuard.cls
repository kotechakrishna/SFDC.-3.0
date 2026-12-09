/**
 * acc-52: blocks files larger than the SAP sync limit (AccountSapSyncCheck.MAX_FILE_BYTES, 3 MB)
 * from being uploaded to an Account, so an Account never holds a file that SAP cannot receive.
 * Covers new files uploaded on an Account (FirstPublishLocationId) and new versions of files
 * already linked to an Account. Inbound API calls (e.g. SAP's AccountInt REST service) are not
 * blocked, so the SAP-to-Salesforce integration keeps working. System Administrators are not
 * blocked either (Account Sync still stops when an Account's files total more than 3 MB).
 * Runs from ContentVersionTrigger (after insert: ContentSize is only known after insert).
 */
public with sharing class AccountFileSizeGuard {
  static final Set<Quiddity> API_CONTEXTS = new Set<Quiddity>{
    Quiddity.REST,
    Quiddity.SOAP,
    Quiddity.BULK_API
  };

  @TestVisible
  static Long limitOverride; // tests only: avoids building a 3 MB blob within the heap limit

  // Separate method so tests can prove the API skip (Quiddity can't be set in a test)
  @TestVisible
  static Boolean isApiContext(Quiddity context) {
    return API_CONTEXTS.contains(context);
  }

  public static void blockLargeAccountFiles(List<ContentVersion> versions) {
    if (isApiContext(Request.getCurrent().getQuiddity())) {
      return;
    }
    // ContentSize is an Integer field, so the bind must be an Integer
    Integer maxBytes = (limitOverride != null
        ? limitOverride
        : AccountSapSyncCheck.MAX_FILE_BYTES)
      .intValue();

    Map<Id, ContentVersion> largeById = new Map<Id, ContentVersion>(
      [
        SELECT Id, ContentSize, ContentDocumentId, FirstPublishLocationId
        FROM ContentVersion
        WHERE Id IN :versions AND ContentSize > :maxBytes
      ]
    );
    if (largeById.isEmpty() || AccountDocSyncHandler.isSystemAdmin()) {
      return;
    }

    Set<Id> docIds = new Set<Id>();
    for (ContentVersion version : largeById.values()) {
      docIds.add(version.ContentDocumentId);
    }
    Set<Id> accountDocIds = new SystemLinkLookup().accountDocumentIds(docIds);

    for (ContentVersion version : versions) {
      ContentVersion large = largeById.get(version.Id);
      if (large == null) {
        continue;
      }
      Boolean onAccount =
        accountDocIds.contains(large.ContentDocumentId) ||
        (large.FirstPublishLocationId != null &&
        large.FirstPublishLocationId.getSObjectType() == Account.SObjectType);
      if (onAccount) {
        version.addError(
          'This file is ' +
            AccountSapSyncCheck.toMb(large.ContentSize) +
            ' MB. Files on an Account can be at most ' +
            AccountSapSyncCheck.toMb(maxBytes) +
            ' MB, because SAP cannot receive larger files. Please compress or split the file.'
        );
      }
    }
  }

  // System mode so Account links the uploader can't see still count; reads Ids only, returns nothing to the user
  without sharing class SystemLinkLookup {
    Set<Id> accountDocumentIds(Set<Id> docIds) {
      Set<Id> result = new Set<Id>();
      for (ContentDocumentLink link : [
        SELECT ContentDocumentId, LinkedEntityId
        FROM ContentDocumentLink
        WHERE ContentDocumentId IN :docIds
        WITH SYSTEM_MODE
      ]) {
        if (link.LinkedEntityId.getSObjectType() == Account.SObjectType) {
          result.add(link.ContentDocumentId);
        }
      }
      return result;
    }
  }
}