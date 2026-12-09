public without sharing class FileUploadController {
  @AuraEnabled
  public static Id uploadFile(
    String recordId,
    String fileName,
    Blob fileContent
  ) {
    ContentVersion contentVersion = new ContentVersion();
    contentVersion.Title = fileName;
    contentVersion.PathOnClient = fileName;
    contentVersion.VersionData = fileContent;
    contentVersion.FirstPublishLocationId = recordId;
    insert contentVersion;
    system.debug('contentVersion id' + contentVersion.FirstPublishLocationId);
    return contentVersion.Id;
  }

  // acc-20: SFtoSAPTransformer sends PDF/DOCX/XLSX(/PPTX) files; whole sync payload must fit the Apex heap.
  @TestVisible
  private static final Set<String> TYPED_EXTENSIONS = new Set<String>{
    'pdf',
    'docx',
    'xlsx'
  };
  @TestVisible
  private static final Integer TYPED_MAX_BYTES = 2 * 1024 * 1024;

  // acc-46: uploading a file of this type marks the Account's Customer AQL as 'Customer'.
  // Also read by AccountSapSyncCheck (Account Sync needs this file when Customer AQL is Customer).
  public static final String DOC_TYPE_AQL = 'Customer AQL';
  @TestVisible
  private static final String AQL_CUSTOMER = 'Customer';
  @TestVisible
  private static final String AQL_NO_EDIT_MESSAGE = 'You cannot set the AQL of this account: you need edit access to the account (it may be locked while it is in approval). The file was not uploaded.';

  // acc-20: upload a typed customer document (Credit Application, W-9, ST-3, GST, PAN ...) to an Account.
  // The type is stored on ContentVersion.ContentVersion__c and sent to SAP by the Account sync.
  @AuraEnabled
  public static Id uploadFileWithType(
    String recordId,
    String fileName,
    Blob fileContent,
    String documentType
  ) {
    if (
      String.isBlank(documentType) ||
      !getDocumentTypeValues().contains(documentType)
    ) {
      throw auraError('Please select a valid document type.');
    }
    if (!isAccountId(recordId)) {
      throw auraError(
        'Documents with a type can only be uploaded to an Account.'
      );
    }
    if (!canReadRecord(recordId)) {
      throw auraError('You do not have access to this Account.');
    }
    if (
      String.isBlank(fileName) ||
      !TYPED_EXTENSIONS.contains(fileName.substringAfterLast('.').toLowerCase())
    ) {
      throw auraError('Only PDF, DOCX and XLSX files can be uploaded.');
    }
    if (fileContent == null || fileContent.size() > TYPED_MAX_BYTES) {
      throw auraError('The file must be 2 MB or smaller.');
    }
    Boolean isAql = DOC_TYPE_AQL.equals(documentType);
    if (isAql && !canEditAql(recordId)) {
      throw auraError(AQL_NO_EDIT_MESSAGE);
    }
    // acc-46: file + Account update succeed or fail together
    Savepoint sp = isAql ? Database.setSavepoint() : null;
    ContentVersion contentVersion = new ContentVersion();
    contentVersion.Title = fileName;
    contentVersion.PathOnClient = fileName;
    contentVersion.VersionData = fileContent;
    contentVersion.FirstPublishLocationId = recordId;
    contentVersion.ContentVersion__c = documentType;
    insert contentVersion;
    if (isAql) {
      try {
        markAqlCustomer(recordId);
      } catch (DmlException e) {
        Database.rollback(sp);
        throw auraError(
          'The file was not uploaded because the account could not be set to Customer AQL: ' +
          e.getDmlMessage(0)
        );
      }
    }
    return contentVersion.Id;
  }

  // acc-46: Customer AQL upload sets Account.Customer_AQL__c = 'Customer' (no DML if it already is).
  private static void markAqlCustomer(Id accountId) {
    List<Account> accounts = [
      SELECT Id, Customer_AQL__c
      FROM Account
      WHERE Id = :accountId
      WITH SYSTEM_MODE
      LIMIT 1
    ];
    if (accounts.isEmpty() || AQL_CUSTOMER.equals(accounts[0].Customer_AQL__c)) {
      return;
    }
    accounts[0].Customer_AQL__c = AQL_CUSTOMER;
    update accounts[0];
  }

  // acc-46: running user must be able to edit the Account record and its Customer_AQL__c field (record access
  // is false while the Account is locked in approval). Mirrors the retired CustomerQualityDocumentController.
  private static Boolean canEditAql(String recordId) {
    if (
      !Schema.SObjectType.Account.isUpdateable() ||
      !Schema.SObjectType.Account.fields.Customer_AQL__c.isUpdateable()
    ) {
      return false;
    }
    List<UserRecordAccess> access = [
      SELECT RecordId, HasEditAccess
      FROM UserRecordAccess
      WHERE UserId = :UserInfo.getUserId() AND RecordId = :recordId
      LIMIT 1
    ];
    return !access.isEmpty() && access[0].HasEditAccess == true;
  }

  // acc-20: active document types (label/value) for the upload card's dropdown.
  @AuraEnabled(cacheable=true)
  public static List<Map<String, String>> getDocumentTypes() {
    List<Map<String, String>> options = new List<Map<String, String>>();
    for (
      Schema.PicklistEntry entry : ContentVersion.ContentVersion__c.getDescribe()
        .getPicklistValues()
    ) {
      if (entry.isActive()) {
        options.add(
          new Map<String, String>{
            'label' => entry.getLabel(),
            'value' => entry.getValue()
          }
        );
      }
    }
    return options;
  }

  // acc-20: one Account file with its document Type, for the list in the typed upload card
  // (the standard Files list cannot show ContentVersion.ContentVersion__c).
  public class AccountFile {
    @AuraEnabled
    public Id contentDocumentId;
    @AuraEnabled
    public String title;
    @AuraEnabled
    public String docType;
    @AuraEnabled
    public String fileExtension;
    @AuraEnabled
    public Integer sizeBytes;
    @AuraEnabled
    public Datetime modifiedDate;
  }

  // acc-20: every file linked to the Account, newest first, with the Type of its latest version.
  // Same visibility as the standard Files list: anyone who can read the Account sees its files.
  @AuraEnabled
  public static List<AccountFile> getAccountFiles(String recordId) {
    if (!isAccountId(recordId) || !canReadRecord(recordId)) {
      return new List<AccountFile>();
    }
    List<AccountFile> files = new List<AccountFile>();
    for (ContentDocumentLink link : [
      SELECT
        ContentDocumentId,
        ContentDocument.Title,
        ContentDocument.FileExtension,
        ContentDocument.ContentSize,
        ContentDocument.ContentModifiedDate,
        ContentDocument.LatestPublishedVersion.ContentVersion__c
      FROM ContentDocumentLink
      WHERE LinkedEntityId = :recordId
      ORDER BY ContentDocument.ContentModifiedDate DESC
      LIMIT 200
    ]) {
      AccountFile file = new AccountFile();
      file.contentDocumentId = link.ContentDocumentId;
      file.title = link.ContentDocument.Title;
      file.docType = link.ContentDocument.LatestPublishedVersion?.ContentVersion__c;
      file.fileExtension = link.ContentDocument.FileExtension;
      file.sizeBytes = link.ContentDocument.ContentSize;
      file.modifiedDate = link.ContentDocument.ContentModifiedDate;
      files.add(file);
    }
    return files;
  }

  private static AuraHandledException auraError(String message) {
    AuraHandledException error = new AuraHandledException(message);
    error.setMessage(message);
    return error;
  }

  // acc-20: the typed upload requires the running user to be able to read the Account (blocks site/guest users).
  private static Boolean canReadRecord(String recordId) {
    List<UserRecordAccess> access = [
      SELECT RecordId, HasReadAccess
      FROM UserRecordAccess
      WHERE UserId = :UserInfo.getUserId() AND RecordId = :recordId
      LIMIT 1
    ];
    return !access.isEmpty() && access[0].HasReadAccess;
  }

  private static Boolean isAccountId(String recordId) {
    try {
      return String.isNotBlank(recordId) &&
        Id.valueOf(recordId).getSObjectType() == Account.SObjectType;
    } catch (StringException e) {
      return false;
    }
  }

  private static Set<String> getDocumentTypeValues() {
    Set<String> values = new Set<String>();
    for (Map<String, String> option : getDocumentTypes()) {
      values.add(option.get('value'));
    }
    return values;
  }
}