/**
 * acc-52: pre-check run by the Account Sync button (accountSync LWC) before an Account is sent to SAP.
 * Checks ONLY what SAP itself requires (user decision 2026-11-16), plus the 3 MB file limit.
 * Evidence (inbound SAP messages for the 128 Salesforce-created customers, codes 0006...): SAP has stored
 * customers with every address field, Search Term, phone, email and currency empty; only Name (NAME_ORG1),
 * Country (COUNTRY) and Partner Function Grouping (BP_GROUP) were never empty. All of them are Branches.
 * Returns every problem as "<Field> (<page section>): <what is wrong>. <what to do>."; empty list = OK to send.
 * Exception, an explicit user requirement (acc-46), not a SAP-required field: an Account whose Customer AQL is
 * 'Customer' must have a file of type FileUploadController.DOC_TYPE_AQL (any version) before it is synced.
 * Exception, an explicit user requirement (2026-12-07): when a Branch has a parent Account, that parent must already
 * have an SAP code (AccountNumber), on every sync (create and update). A Branch without a parent is not checked.
 * Business rule only; the parent is not sent in the payload.
 * Only reads data; SAPIntegration.postDataToSAPAccount and the other sync paths are unchanged.
 */
public with sharing class AccountSapSyncCheck {
  // Every attached PDF/DOCX/XLSX/PPTX is base64-encoded into the SAP payload (SFtoSAPTransformer).
  // Also the per-file upload limit on Accounts (AccountFileSizeGuard).
  public static final Long MAX_FILE_BYTES = 3 * 1024 * 1024;
  static final Set<String> SYNCED_FILE_TYPES = new Set<String>{
    'PDF',
    'XLSX',
    'DOCX',
    'PPTX'
  };

  // SAP-required field -> what to enter when it is empty
  static final Map<SObjectField, String> REQUIRED_FIELDS = new Map<SObjectField, String>{
    Account.Name => 'Enter the account name.',
    Account.Country__c => 'Pick the country.'
  };
  // Branch only (BP_GROUP); set when the branch is created (New Branch), not on the record page
  static final Map<SObjectField, String> REQUIRED_BRANCH_FIELDS = new Map<SObjectField, String>{
    Account.Partner_Function_Grouping__c => 'It is set when the branch is created (New Branch) and is not on the page. Ask your Salesforce admin to fill it.'
  };

  @TestVisible
  static final String AQL_CUSTOMER = 'Customer';

  @TestVisible
  static final String NO_ACCESS_MESSAGE = 'This Account could not be read. It may have been deleted, or you may not have access to it.';

  // with sharing + explicit SYSTEM_MODE on purpose: read-only check that returns only labels and file
  // names/sizes. API 67 queries run in user mode by default, and sales users (PGP Minimum Access) lack FLS
  // on some Account fields, which made the query throw.
  @AuraEnabled
  public static List<String> getSyncProblems(Id accId) {
    if (!Schema.SObjectType.Account.isAccessible()) {
      return new List<String>{ NO_ACCESS_MESSAGE };
    }
    List<Account> accounts = [
      SELECT
        Id,
        Name,
        Record_Type_Name__c,
        Accout_Status__c,
        Country__c,
        Partner_Function_Grouping__c,
        Customer_AQL__c,
        ParentId
      FROM Account
      WHERE Id = :accId
      WITH SYSTEM_MODE
      LIMIT 1
    ];
    if (accounts.isEmpty()) {
      return new List<String>{ NO_ACCESS_MESSAGE };
    }
    if (accounts[0].ParentId != null) {
      // The user syncing a Branch often has no sharing access to the parent Entity; with sharing,
      // Parent.AccountNumber then comes back empty and the Branch would be blocked wrongly.
      accounts[0].Parent = new ParentReader().readParent(accounts[0].ParentId);
    }
    Long total = 0;
    List<String> fileLines = new List<String>();
    for (ContentDocumentLink link : [
      SELECT ContentDocument.Title, ContentDocument.ContentSize
      FROM ContentDocumentLink
      WHERE
        LinkedEntityId = :accId
        AND ContentDocument.FileType IN :SYNCED_FILE_TYPES
      ORDER BY ContentDocument.ContentSize DESC
    ]) {
      Integer size = link.ContentDocument.ContentSize;
      if (size != null) {
        total += size;
        fileLines.add(link.ContentDocument.Title + ' (' + toMb(size) + ' MB)');
      }
    }
    Boolean hasAqlFile = false;
    if (AQL_CUSTOMER.equals(accounts[0].Customer_AQL__c)) {
      // ANY version of a linked file typed Customer AQL counts (not only the latest).
      // Two steps: ContentDocumentLink is not allowed in a semi-join subquery.
      Set<Id> docIds = new Set<Id>();
      for (ContentDocumentLink link : [
        SELECT ContentDocumentId
        FROM ContentDocumentLink
        WHERE LinkedEntityId = :accId
        WITH SYSTEM_MODE
      ]) {
        docIds.add(link.ContentDocumentId);
      }
      hasAqlFile =
        !docIds.isEmpty() &&
        ![
          SELECT Id
          FROM ContentVersion
          WHERE
            ContentDocumentId IN :docIds
            AND ContentVersion__c = :FileUploadController.DOC_TYPE_AQL
          WITH SYSTEM_MODE
          LIMIT 1
        ].isEmpty();
    }
    return check(accounts[0], total, fileLines, hasAqlFile);
  }

  @TestVisible
  static List<String> check(Account acc, Long fileBytes) {
    return check(acc, fileBytes, new List<String>());
  }

  @TestVisible
  static List<String> check(
    Account acc,
    Long fileBytes,
    List<String> fileLines
  ) {
    // existing callers: no AQL file information, so the AQL document rule is not applied
    return check(acc, fileBytes, fileLines, true);
  }

  // hasAqlFile: true when a file typed Customer AQL is linked to the Account (any version)
  @TestVisible
  static List<String> check(
    Account acc,
    Long fileBytes,
    List<String> fileLines,
    Boolean hasAqlFile
  ) {
    List<String> problems = new List<String>();

    Map<SObjectField, String> required = new Map<SObjectField, String>(
      REQUIRED_FIELDS
    );
    if (acc.Record_Type_Name__c == 'Branch') {
      required.putAll(REQUIRED_BRANCH_FIELDS);
    }
    for (SObjectField field : required.keySet()) {
      Object value = acc.get(field);
      if (value == null || String.isBlank(String.valueOf(value))) {
        problems.add(
          fieldLocation(field, acc) + ': empty. ' + required.get(field)
        );
      }
    }

    // Branch: the parent Account must be in SAP first (acc.Parent is null when only ParentId is set in memory)
    if (acc.Record_Type_Name__c == 'Branch') {
      // A Branch without a parent syncs as before (user decision 2026-12-07)
      String parentLocation = fieldLocation(Account.ParentId, acc);
      if (
        acc.ParentId != null &&
        (acc.Parent == null || String.isBlank(acc.Parent.AccountNumber))
      ) {
        // "Go to <parent name>": plain text, no Id. The accountSync LWC turns the name into a link
        // to the parent (Id from getParentId). No "Go to" when the parent could not be read (e.g. deleted).
        String goToText = '';
        if (acc.Parent != null) {
          String parentName = String.isBlank(acc.Parent.Name)
            ? 'Parent Account'
            : acc.Parent.Name;
          goToText = PARENT_GO_TO + parentName;
        }
        problems.add(parentLocation + PARENT_NOT_SYNCED + goToText);
      }
    }

    if (AQL_CUSTOMER.equals(acc.Customer_AQL__c) && hasAqlFile != true) {
      problems.add(
        fieldLocation(Account.Customer_AQL__c, acc) +
          ': Customer AQL is Customer, so upload the AQL document of the customer with type Customer AQL before syncing.'
      );
    }

    if (fileBytes != null && fileBytes > MAX_FILE_BYTES) {
      String files = fileLines == null || fileLines.isEmpty()
        ? ''
        : ' Files: ' + String.join(fileLines, ', ') + '.';
      problems.add(
        'Files (Files list on the page): ' +
          toMb(fileBytes) +
          ' MB of PDF/Office files are attached, but SAP accepts at most ' +
          toMb(MAX_FILE_BYTES) +
          ' MB. Delete or compress files until the total is under ' +
          toMb(MAX_FILE_BYTES) +
          ' MB.' +
          files
      );
    }
    return problems;
  }

  // "Field label (page section)" for the Account record pages; section depends on record type and status
  @TestVisible
  static String fieldLocation(SObjectField field, Account acc) {
    String section;
    Boolean isBranch = acc.Record_Type_Name__c == 'Branch';
    if (field == Account.Partner_Function_Grouping__c) {
      section = null;
    } else if (
      field == Account.Name ||
      field == Account.Customer_AQL__c ||
      field == Account.ParentId
    ) {
      section = 'Account Information';
    } else if (isBranch && acc.Accout_Status__c == 'Active') {
      section = 'Address';
    } else {
      section = 'Branch Address';
    }
    // ParentId's own label is "Parent Account ID"; the record page shows "Parent Account"
    String fieldLabel = field == Account.ParentId
      ? 'Parent Account'
      : field.getDescribe().getLabel();
    return section == null ? fieldLabel : fieldLabel + ' (' + section + ')';
  }

  // Parent message parts; the accountSync LWC finds " Go to " in the Parent Account line and links the name after it
  @TestVisible
  static final String PARENT_NOT_SYNCED = ': Sync the Parent Account first.';
  @TestVisible
  static final String PARENT_GO_TO = ' Go to ';

  // Parent Account Id of the Account, for the "Go to <parent name>" link in the Account Sync popup.
  // System mode: only the Id is returned, and sales users may lack FLS on Parent Account.
  @AuraEnabled
  public static Id getParentId(Id accId) {
    List<Account> accounts = [
      SELECT ParentId
      FROM Account
      WHERE Id = :accId
      WITH SYSTEM_MODE
      LIMIT 1
    ];
    return accounts.isEmpty() ? null : accounts[0].ParentId;
  }

  // Reads only the parent's Name and SAP code, whatever the user's sharing access to the parent
  @TestVisible
  without sharing class ParentReader {
    @TestVisible
    Account readParent(Id parentId) {
      List<Account> parents = [
        SELECT Id, Name, AccountNumber
        FROM Account
        WHERE Id = :parentId
        WITH SYSTEM_MODE
        LIMIT 1
      ];
      return parents.isEmpty() ? null : parents[0];
    }
  }

  public static String toMb(Long bytes) {
    return String.valueOf((Decimal.valueOf(bytes) / (1024 * 1024)).setScale(1));
  }
}