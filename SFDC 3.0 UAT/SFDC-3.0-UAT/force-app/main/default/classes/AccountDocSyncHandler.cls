public without sharing class AccountDocSyncHandler {
  // acc-20: confidential credit/tax document types (ContentVersion.ContentVersion__c) stay on the Account only.
  @TestVisible
  private static final Set<String> CONFIDENTIAL_DOC_TYPES = new Set<String>{
    'Credit Application',
    'W-9',
    'ST-3',
    'Resale Certificate', // acc-29
    'Sales & Use Tax', // acc-29
    'Legal Document', // acc-29
    'GST Certificate',
    'PAN Card',
    'Cancelled Cheque',
    'Incorporation Certificate',
    'Contract',
    'NDA'
  };

  public static void syncAccountDocsToOpportunities(
    List<ContentDocumentLink> newLinks
  ) {
    Set<Id> accountIds = new Set<Id>();
    Map<Id, List<Id>> accountToDocIds = new Map<Id, List<Id>>();

    Set<Id> confidentialDocIds = getConfidentialDocIds(newLinks);

    for (ContentDocumentLink cdl : newLinks) {
      if (
        cdl.LinkedEntityId.getSObjectType() == Account.SObjectType &&
        !confidentialDocIds.contains(cdl.ContentDocumentId)
      ) {
        accountIds.add(cdl.LinkedEntityId);
        if (!accountToDocIds.containsKey(cdl.LinkedEntityId)) {
          accountToDocIds.put(cdl.LinkedEntityId, new List<Id>());
        }
        accountToDocIds.get(cdl.LinkedEntityId).add(cdl.ContentDocumentId);
      }
    }

    if (accountIds.isEmpty()) {
      return;
    }

    Map<Id, List<Opportunity>> accountOpps = new Map<Id, List<Opportunity>>();
    for (Opportunity opp : [
      SELECT Id, AccountId
      FROM Opportunity
      WHERE AccountId IN :accountIds AND IsClosed = FALSE
    ]) {
      if (!accountOpps.containsKey(opp.AccountId)) {
        accountOpps.put(opp.AccountId, new List<Opportunity>());
      }
      accountOpps.get(opp.AccountId).add(opp);
    }

    if (accountOpps.isEmpty()) {
      return;
    }

    Set<String> existingLinks = new Set<String>();
    Set<Id> allDocIds = new Set<Id>();
    for (List<Id> docIds : accountToDocIds.values()) {
      allDocIds.addAll(docIds);
    }
    Set<Id> allOppIds = new Set<Id>();
    for (List<Opportunity> opps : accountOpps.values()) {
      for (Opportunity opp : opps) {
        allOppIds.add(opp.Id);
      }
    }
    for (ContentDocumentLink existing : [
      SELECT ContentDocumentId, LinkedEntityId
      FROM ContentDocumentLink
      WHERE ContentDocumentId IN :allDocIds AND LinkedEntityId IN :allOppIds
    ]) {
      existingLinks.add(
        '' + existing.ContentDocumentId + existing.LinkedEntityId
      );
    }

    List<ContentDocumentLink> linksToInsert = new List<ContentDocumentLink>();
    for (Id accountId : accountToDocIds.keySet()) {
      List<Opportunity> opps = accountOpps.get(accountId);
      if (opps == null) {
        continue;
      }
      for (Id docId : accountToDocIds.get(accountId)) {
        for (Opportunity opp : opps) {
          String key = '' + docId + opp.Id;
          if (!existingLinks.contains(key)) {
            linksToInsert.add(
              new ContentDocumentLink(
                ContentDocumentId = docId,
                LinkedEntityId = opp.Id,
                ShareType = 'V',
                Visibility = 'AllUsers'
              )
            );
          }
        }
      }
    }

    if (!linksToInsert.isEmpty()) {
      insert linksToInsert;
    }
  }

  // acc-20: documents on Accounts whose latest version is tagged with a confidential type.
  private static Set<Id> getConfidentialDocIds(
    List<ContentDocumentLink> newLinks
  ) {
    Set<Id> accountDocIds = new Set<Id>();
    for (ContentDocumentLink cdl : newLinks) {
      if (cdl.LinkedEntityId.getSObjectType() == Account.SObjectType) {
        accountDocIds.add(cdl.ContentDocumentId);
      }
    }
    Set<Id> confidentialDocIds = new Set<Id>();
    if (accountDocIds.isEmpty()) {
      return confidentialDocIds;
    }
    for (ContentVersion version : [
      SELECT ContentDocumentId
      FROM ContentVersion
      WHERE
        ContentDocumentId IN :accountDocIds
        AND IsLatest = TRUE
        AND ContentVersion__c IN :CONFIDENTIAL_DOC_TYPES
    ]) {
      confidentialDocIds.add(version.ContentDocumentId);
    }
    return confidentialDocIds;
  }

  public static void preventCustomerDocDeletion(List<ContentDocument> docs) {
    Set<Id> docIds = new Set<Id>();
    for (ContentDocument doc : docs) {
      docIds.add(doc.Id);
    }

    Set<Id> linkedToAccounts = new Set<Id>();
    for (ContentDocumentLink cdl : [
      SELECT ContentDocumentId, LinkedEntityId
      FROM ContentDocumentLink
      WHERE ContentDocumentId IN :docIds
    ]) {
      if (
        cdl.LinkedEntityId != null &&
        cdl.LinkedEntityId.getSObjectType() == Account.SObjectType
      ) {
        linkedToAccounts.add(cdl.ContentDocumentId);
      }
    }

    // Admins (System Administrator profile) may delete Account files
    if (linkedToAccounts.isEmpty() || isSystemAdmin()) {
      return;
    }

    for (ContentDocument doc : docs) {
      if (linkedToAccounts.contains(doc.Id)) {
        doc.addError(
          'Customer documents cannot be deleted. Please upload a new version instead, or ask a System Administrator to delete it.'
        );
      }
    }
  }

  @TestVisible
  static Boolean adminOverride; // tests only: the test runner is usually an admin

  // System Administrator profile: may delete Account files and add Account files over the 3 MB limit (AccountFileSizeGuard)
  public static Boolean isSystemAdmin() {
    if (adminOverride != null) {
      return adminOverride;
    }
    return [
        SELECT Name
        FROM Profile
        WHERE Id = :UserInfo.getProfileId()
        WITH SYSTEM_MODE
      ]
      .Name == Constant.SYSTEM_ADMIN_PROFILE;
  }
}