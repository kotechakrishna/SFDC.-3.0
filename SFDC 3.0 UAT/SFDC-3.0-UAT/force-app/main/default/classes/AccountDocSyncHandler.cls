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

  // Approval Status values from submission onwards: files on these Accounts are locked.
  @TestVisible
  private static final Set<String> LOCKED_APPROVAL_STATUSES = new Set<String>{
    'Submitted For Approval',
    'Under Secondary Approval',
    'Under Final Approval',
    'Approved'
  };
  // Account Status values of existing customers (incl. SAP customers loaded before the approval process).
  @TestVisible
  private static final Set<String> LOCKED_ACCOUNT_STATUSES = new Set<String>{
    'Active',
    'Inactive'
  };

  // Files on an approved Account (in approval, Approved, or an Active/Inactive customer) can only be
  // deleted by a System Administrator or one of that Account's approvers (Approver 1/2/3).
  // Before approval (prospect, draft, rejected new account) anyone may delete them.
  public static void preventCustomerDocDeletion(List<ContentDocument> docs) {
    Set<Id> docIds = new Map<Id, ContentDocument>(docs).keySet();

    Map<Id, Set<Id>> accountIdsByDoc = new Map<Id, Set<Id>>();
    Set<Id> allAccountIds = new Set<Id>();
    for (ContentDocumentLink cdl : [
      SELECT ContentDocumentId, LinkedEntityId
      FROM ContentDocumentLink
      WHERE ContentDocumentId IN :docIds
    ]) {
      if (
        cdl.LinkedEntityId != null &&
        cdl.LinkedEntityId.getSObjectType() == Account.SObjectType
      ) {
        if (!accountIdsByDoc.containsKey(cdl.ContentDocumentId)) {
          accountIdsByDoc.put(cdl.ContentDocumentId, new Set<Id>());
        }
        accountIdsByDoc.get(cdl.ContentDocumentId).add(cdl.LinkedEntityId);
        allAccountIds.add(cdl.LinkedEntityId);
      }
    }

    // Admins (System Administrator profile) may delete Account files
    if (allAccountIds.isEmpty() || isSystemAdmin()) {
      return;
    }

    Id userId = UserInfo.getUserId();
    Set<Id> lockedAccountIds = new Set<Id>();
    for (Account acc : [
      SELECT
        Id,
        Approval_Status__c,
        Accout_Status__c,
        Approver_1__c,
        Approver_2__c,
        Approver_3__c
      FROM Account
      WHERE Id IN :allAccountIds
    ]) {
      Boolean approved =
        LOCKED_APPROVAL_STATUSES.contains(acc.Approval_Status__c) ||
        LOCKED_ACCOUNT_STATUSES.contains(acc.Accout_Status__c);
      Boolean isApprover =
        userId == acc.Approver_1__c ||
        userId == acc.Approver_2__c ||
        userId == acc.Approver_3__c;
      if (approved && !isApprover) {
        lockedAccountIds.add(acc.Id);
      }
    }
    if (lockedAccountIds.isEmpty()) {
      return;
    }

    for (ContentDocument doc : docs) {
      Set<Id> accountIds = accountIdsByDoc.get(doc.Id);
      if (accountIds == null) {
        continue;
      }
      for (Id accountId : accountIds) {
        if (lockedAccountIds.contains(accountId)) {
          doc.addError(
            'Documents on an approved account cannot be deleted. Please upload a new version instead, or ask the account\'s approver or a System Administrator to delete it.'
          );
          break;
        }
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