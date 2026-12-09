/**
 * Account UFRS-29: SendToFinancePreviewController.getPreview (data of the Send To Finance preview). It runs the same gate as
 * SalesRecommendationNotifier.sendManual (approval count from approvedCountOverride, Finance recipient from queueEmailOverride,
 * since ProcessInstance and User Matrix rows cannot be set up in a test), then reads the email template's getters. Approval
 * comments come through SalesRecommendationNoticeController.mockSteps (ProcessInstanceStep cannot be inserted).
 * The missing count is checked against the rows returned, plus the specific rows that must be missing.
 * Opening the preview never writes Error_Log__c (not even for a missing Finance recipient).
 */
@IsTest
private class SendToFinancePreviewControllerTest {
  private static final String QUEUE_EMAIL = 'finance.us@acc29prv.invalid';
  private static final String PI = '04g000000000002AAA';
  private static final List<String> ALL_TYPES = new List<String>{
    'W-9', 'ST-3', 'Credit Application', 'Resale Certificate', 'Sales & Use Tax', 'Legal Document'
  };

  private static Integer seq = 0;

  // ------------------------------------------------------------------ helpers

  private static Account newAccount(String country, String rt, String pfg) {
    seq++;
    return new Account(
      Name = 'SFP Account ' + seq,
      RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get(rt).getRecordTypeId(),
      Country__c = country,
      Partner_Function_Grouping__c = pfg,
      Accout_Status__c = 'Prospect'
    );
  }

  /** A US Branch Sold-To account that passes the gate (hooks set for it). */
  private static Account gatePassingAccount() {
    Account a = newAccount('US', 'Branch', 'BP01');
    insert a;
    hooks(a.Id, 1);
    return a;
  }

  private static void hooks(Id accId, Integer approved) {
    SalesRecommendationNotifier.queueEmailOverride = new Map<String, List<String>>{ 'US' => new List<String>{ QUEUE_EMAIL } };
    SalesRecommendationNotifier.csrOverride = new Map<String, CSR_Contact__mdt>();
    SalesRecommendationNotifier.approvedCountOverride = new Map<Id, Integer>{ accId => approved };
  }

  private static ContentVersion file(String title, String docType, Id parentId, Integer bytes) {
    return new ContentVersion(
      Title = title,
      PathOnClient = title + '.pdf',
      VersionData = Blob.valueOf('x'.repeat(bytes)),
      ContentVersion__c = docType,
      FirstPublishLocationId = parentId
    );
  }

  private static ProcessInstanceStep step(String status, String comments, String actorName) {
    Map<String, Object> m = new Map<String, Object>{
      'attributes' => new Map<String, Object>{ 'type' => 'ProcessInstanceStep' },
      'ProcessInstanceId' => PI,
      'StepStatus' => status,
      'Comments' => comments,
      'Actor' => new Map<String, Object>{
        'attributes' => new Map<String, Object>{ 'type' => 'User' },
        'Name' => actorName
      }
    };
    return (ProcessInstanceStep) JSON.deserialize(JSON.serialize(m), ProcessInstanceStep.class);
  }

  private static SendToFinancePreviewController.Preview preview(Id accId) {
    SendToFinancePreviewController.Preview p;
    Test.startTest();
    p = SendToFinancePreviewController.getPreview(accId);
    Test.stopTest();
    return p;
  }

  private static SendToFinancePreviewController.Section section(SendToFinancePreviewController.Preview p, String title) {
    for (SendToFinancePreviewController.Section s : p.sections) {
      if (s.title == title) {
        return s;
      }
    }
    Assert.fail('no section ' + title);
    return null;
  }

  private static SendToFinancePreviewController.Item item(SendToFinancePreviewController.Preview p, String title, String label) {
    for (SendToFinancePreviewController.Item i : section(p, title).rows) {
      if (i.label == label) {
        return i;
      }
    }
    Assert.fail('no row ' + label + ' in ' + title);
    return null;
  }

  private static SendToFinancePreviewController.DocType doc(SendToFinancePreviewController.Preview p, String docType) {
    for (SendToFinancePreviewController.DocType d : p.documents) {
      if (d.docType == docType) {
        return d;
      }
    }
    Assert.fail('no doc type ' + docType);
    return null;
  }

  /** Missing rows + missing document types, counted from what the preview returned. */
  private static Integer countMissing(SendToFinancePreviewController.Preview p) {
    Integer n = 0;
    for (SendToFinancePreviewController.Section s : p.sections) {
      for (SendToFinancePreviewController.Item i : s.rows) {
        if (i.missing) {
          n++;
        }
      }
    }
    for (SendToFinancePreviewController.DocType d : p.documents) {
      if (d.missing) {
        n++;
      }
    }
    return n;
  }

  private static void assertBlocked(SendToFinancePreviewController.Preview p, String message, String why) {
    Assert.isFalse(p.canSend, why + ': canSend');
    Assert.areEqual(message, p.blockedMessage, why + ': message');
    Assert.isTrue(p.sections.isEmpty(), why + ': no sections');
    Assert.isTrue(p.documents.isEmpty(), why + ': no documents');
    Assert.areEqual(0, p.missingCount, why + ': missing count');
    Assert.isFalse(SalesRecommendationNoticeController.renderAllowed, why + ': render guard still closed');
    Assert.isNull(p.toRecipients, why + ': no To');
    Assert.isNull(p.ccRecipients, why + ': no CC');
    Assert.isNull(p.subject, why + ': no subject');
  }

  // ------------------------------------------------------------------ gate

  @IsTest
  static void nullIdIsBlocked() {
    assertBlocked(preview(null), 'No account was provided.', 'null id');
  }

  @IsTest
  static void nonAccountIdIsBlockedWithTheGenericAccessMessage() {
    assertBlocked(preview(UserInfo.getUserId()), 'You do not have edit access to this account.', 'non-account id');
  }

  @IsTest
  static void userWithoutEditAccessIsBlocked() {
    Account acc = gatePassingAccount();
    User u;
    System.runAs(new User(Id = UserInfo.getUserId())) {
      u = new User(
        ProfileId = [SELECT Id FROM Profile WHERE Name = 'Minimum Access - Salesforce' LIMIT 1].Id,
        Username = 'sfp.noacc@acc29prv.invalid',
        Email = 'sfp.noacc@acc29prv.invalid',
        FirstName = 'Sfp',
        LastName = 'NoAccess',
        Alias = 'sfpnoa',
        TimeZoneSidKey = 'GMT',
        LocaleSidKey = 'en_US',
        EmailEncodingKey = 'UTF-8',
        LanguageLocaleKey = 'en_US'
      );
      insert u;
    }

    SendToFinancePreviewController.Preview p;
    System.runAs(u) {
      p = preview(acc.Id);
    }

    assertBlocked(p, 'You do not have edit access to this account.', 'no edit access');
  }

  @IsTest
  static void accountsOutsideTheTargetAreBlocked() {
    Account entity = newAccount('US', 'Parent_Entity', 'BP01');
    Account shipTo = newAccount('US', 'Branch', 'BP05');
    Account india = newAccount('IN', 'Branch', 'BP01');
    insert new List<Account>{ entity, shipTo, india };
    SalesRecommendationNotifier.queueEmailOverride = new Map<String, List<String>>{ 'US' => new List<String>{ QUEUE_EMAIL } };
    SalesRecommendationNotifier.approvedCountOverride = new Map<Id, Integer>{ entity.Id => 1, shipTo.Id => 1, india.Id => 1 };

    Test.startTest();
    List<SendToFinancePreviewController.Preview> ps = new List<SendToFinancePreviewController.Preview>{
      SendToFinancePreviewController.getPreview(entity.Id),
      SendToFinancePreviewController.getPreview(shipTo.Id),
      SendToFinancePreviewController.getPreview(india.Id)
    };
    Test.stopTest();

    for (SendToFinancePreviewController.Preview p : ps) {
      assertBlocked(p, 'This is not a USA or Canada Sold-To branch account, so it cannot be sent to Finance.', 'wrong type');
    }
  }

  @IsTest
  static void accountWithoutApprovalIsBlocked() {
    Account acc = newAccount('US', 'Branch', 'BP01');
    insert acc;
    hooks(acc.Id, 0);

    assertBlocked(
      preview(acc.Id),
      'The account has not been approved yet, so it cannot be sent to Finance.',
      'no approval'
    );
  }

  // no recipient: blocked, and opening the preview writes no Error_Log__c
  @IsTest
  static void accountWithoutFinanceRecipientIsBlockedWithoutALog() {
    Account acc = newAccount('US', 'Branch', 'BP01');
    insert acc;
    hooks(acc.Id, 1);
    SalesRecommendationNotifier.queueEmailOverride = new Map<String, List<String>>();

    SendToFinancePreviewController.Preview p = preview(acc.Id);

    assertBlocked(p, 'No Finance recipient is configured for US. Please contact your administrator.', 'no recipient');
    Assert.areEqual(0, [SELECT COUNT() FROM Error_Log__c], 'the preview writes no Error_Log__c');
  }

  // ------------------------------------------------------------------ content

  // complete account: every value filled, comments, one file of each type -> nothing missing
  @IsTest
  static void completeAccountHasNothingMissing() {
    Account acc = newAccount('US', 'Branch', 'BP01');
    acc.AccountNumber = '7012345';
    acc.CSR__c = 'Rekha Patel';
    acc.Line_of_Business__c = 'Cosmetic & Perfume (CP)';
    acc.Category__c = 'CP01';
    acc.Sub_Category__c = 'CPCP';
    acc.Annual_Sales_Value__c = 2500000;
    acc.Line_of_Credit_Requested__c = 75000.5;
    insert acc;
    hooks(acc.Id, 1);
    SalesRecommendationNotifier.csrOverride = new Map<String, CSR_Contact__mdt>{
      'fixture' => new CSR_Contact__mdt(CSR_Name__c = 'Rekha Patel', Email__c = 'csr.rekha@acc29prv.invalid', Active__c = true)
    };
    List<ContentVersion> cvs = new List<ContentVersion>();
    for (String t : ALL_TYPES) {
      cvs.add(file('Doc ' + t, t, acc.Id, 10));
    }
    insert cvs;
    SalesRecommendationNoticeController.mockSteps = new List<ProcessInstanceStep>{
      step('Approved', 'Looks fine', 'Asha Approver'),
      step('Started', 'Please recommend 30 days', 'Sam Sales')
    };

    SendToFinancePreviewController.Preview p = preview(acc.Id);

    Assert.isTrue(p.canSend, 'can send: ' + p.blockedMessage);
    Assert.isNull(p.blockedMessage, 'no blocked message');
    Assert.areEqual(acc.Name, p.accountName, 'account name');
    Assert.areEqual(0, p.missingCount, 'nothing missing');
    Assert.areEqual(0, countMissing(p), 'rows agree');
    Assert.areEqual(3, p.sections.size(), 'three sections');
    Assert.areEqual(
      new List<String>{ 'Sales Recommendation', 'Comments', 'Account' },
      new List<String>{ p.sections[0].title, p.sections[1].title, p.sections[2].title },
      'section order'
    );
    Assert.areEqual('USD 2,500,000', item(p, 'Sales Recommendation', 'Estimated Annual Sales Value').value, 'sales value');
    Assert.areEqual('Please recommend 30 days', item(p, 'Comments', 'Sales rep (Sam Sales)').value, 'comment');
    Assert.areEqual('7012345', item(p, 'Account', 'SAP Customer Number').value, 'SAP number');
    Assert.isNull(item(p, 'Account', 'SAP Customer Number').hintText, 'no hint when the SAP number is set');
    // recipients and subject (queue address from the override; owner = the running user; CSR from the override row)
    User owner = [SELECT Name, Email FROM User WHERE Id = :UserInfo.getUserId()];
    Assert.areEqual(QUEUE_EMAIL, p.toRecipients, 'To is the queue address');
    Assert.isTrue(p.ccRecipients.contains(owner.Name + ' <' + owner.Email + '>'), 'CC has the owner: ' + p.ccRecipients);
    Assert.isTrue(p.ccRecipients.contains('Rekha Patel <csr.rekha@acc29prv.invalid>'), 'CC has the CSR: ' + p.ccRecipients);
    Assert.isNotNull(p.subject, 'subject');
    Assert.isTrue(p.subject.contains(acc.Name), 'subject names the account: ' + p.subject);
    Assert.areEqual(6, p.documents.size(), 'six document types');
    Assert.areEqual(
      ALL_TYPES,
      new List<String>{
        p.documents[0].docType, p.documents[1].docType, p.documents[2].docType,
        p.documents[3].docType, p.documents[4].docType, p.documents[5].docType
      },
      'fixed document order'
    );
    for (SendToFinancePreviewController.DocType d : p.documents) {
      Assert.isFalse(d.missing, d.docType + ' present');
      Assert.areEqual(1, d.files.size(), d.docType + ' one file');
    }
  }

  // blank values and no comments are missing; "-" label rows get the section name
  @IsTest
  static void blankValuesAndNoCommentsAreMissing() {
    Account acc = gatePassingAccount();
    SalesRecommendationNoticeController.mockSteps = new List<ProcessInstanceStep>();

    SendToFinancePreviewController.Preview p = preview(acc.Id);

    Assert.isTrue(p.canSend, p.blockedMessage);
    Assert.isTrue(item(p, 'Sales Recommendation', 'Estimated Annual Sales Value').missing, 'sales value missing');
    Assert.areEqual('', item(p, 'Sales Recommendation', 'Estimated Annual Sales Value').value, 'blank value is empty text');
    Assert.isTrue(item(p, 'Sales Recommendation', 'Credit Limit Recommended').missing, 'credit missing');
    SendToFinancePreviewController.Item sap = item(p, 'Account', 'SAP Customer Number');
    Assert.isFalse(sap.missing, 'a blank SAP number is not missing: SAP assigns it');
    Assert.areEqual('', sap.value, 'blank SAP number shows no value');
    Assert.areEqual('Assigned by SAP after creation', sap.hintText, 'hint');
    Assert.isFalse(item(p, 'Account', 'Account Name').missing, 'name present');
    Assert.isTrue(item(p, 'Comments', 'Comments').missing, 'comments missing');
    Assert.areEqual(1, section(p, 'Comments').rows.size(), 'one comments row');
    Assert.areEqual(countMissing(p), p.missingCount, 'missing count = missing rows + missing document types');
    Assert.isTrue(p.missingCount >= 3 + 6, 'at least the 3 rows and all 6 document types: ' + p.missingCount);
  }

  // CC never repeats the To address: when the queue address is the owner's, the owner is left out of CC
  @IsTest
  static void ccNeverRepeatsTheToAddress() {
    Account acc = gatePassingAccount();
    User owner = [SELECT Email FROM User WHERE Id = :UserInfo.getUserId()];
    SalesRecommendationNotifier.queueEmailOverride = new Map<String, List<String>>{ 'US' => new List<String>{ owner.Email } };

    SendToFinancePreviewController.Preview p = preview(acc.Id);

    Assert.areEqual(owner.Email, p.toRecipients, 'To');
    Assert.isFalse(p.ccRecipients.contains(owner.Email), 'owner is already in To: ' + p.ccRecipients);
  }

  // ------------------------------------------------------------------ documents

  @IsTest
  static void noFilesMakesAllSixDocumentTypesMissing() {
    Account acc = gatePassingAccount();

    SendToFinancePreviewController.Preview p = preview(acc.Id);

    Assert.areEqual(6, p.documents.size(), 'six document types');
    for (SendToFinancePreviewController.DocType d : p.documents) {
      Assert.isTrue(d.missing, d.docType + ' missing');
      Assert.isTrue(d.files.isEmpty(), d.docType + ' no files');
    }
  }

  @IsTest
  static void oneW9LeavesFiveTypesMissing() {
    Account acc = gatePassingAccount();
    insert file('Only W9', 'W-9', acc.Id, 10);

    SendToFinancePreviewController.Preview p = preview(acc.Id);

    Integer present = 0;
    for (SendToFinancePreviewController.DocType d : p.documents) {
      if (!d.missing) {
        present++;
      }
    }
    Assert.areEqual(1, present, 'one present');
    SendToFinancePreviewController.DocFile f = doc(p, 'W-9').files[0];
    Assert.areEqual('Only W9', f.title, 'title');
    Assert.areEqual('pdf', f.fileExtension, 'extension');
    Assert.isTrue(f.willAttach, 'will attach');
    Assert.isNotNull(f.contentDocumentId, 'document id');
  }

  @IsTest
  static void filesOfOneTypeAreListedNewestFirstAndOtherTypesAreExcluded() {
    Account acc = gatePassingAccount();
    insert file('First', 'W-9', acc.Id, 10);
    insert file('Second', 'W-9', acc.Id, 10);
    insert new List<ContentVersion>{
      file('Other Doc', 'Other', acc.Id, 10),
      file('Untyped', null, acc.Id, 10),
      file('AQL', 'Customer AQL', acc.Id, 10)
    };

    SendToFinancePreviewController.Preview p = preview(acc.Id);

    List<SendToFinancePreviewController.DocFile> w9 = doc(p, 'W-9').files;
    Assert.areEqual(2, w9.size(), 'two W-9 files');
    Assert.areEqual(new List<String>{ 'Second', 'First' }, new List<String>{ w9[0].title, w9[1].title }, 'newest first');
    Integer listed = 0;
    for (SendToFinancePreviewController.DocType d : p.documents) {
      listed += d.files.size();
    }
    Assert.areEqual(2, listed, 'other and untyped files are not listed');
  }

  @IsTest
  static void fileSizeIsShownInMegabytes() {
    Account acc = gatePassingAccount();
    insert file('Half Meg', 'W-9', acc.Id, 524288);
    insert file('Tiny', 'ST-3', acc.Id, 1);

    SendToFinancePreviewController.Preview p = preview(acc.Id);

    Assert.areEqual(0.5, doc(p, 'W-9').files[0].sizeMb, '512 KB is 0.50 MB');
    Assert.areEqual(0, doc(p, 'ST-3').files[0].sizeMb, '1 byte rounds to 0.00 MB');
  }

  // over the file-count cap: willAttach is false for the files the email leaves out, matching selectAttachments
  @IsTest
  static void filesOverTheCountCapAreMarkedNotAttached() {
    Account acc = gatePassingAccount();
    insert file('Cap A', 'W-9', acc.Id, 10);
    insert file('Cap B', 'W-9', acc.Id, 10);
    insert file('Cap C', 'ST-3', acc.Id, 10);
    SalesRecommendationNotifier.MAX_FILES = 1;

    SendToFinancePreviewController.Preview p = preview(acc.Id);

    Assert.isTrue(doc(p, 'ST-3').files[0].willAttach, 'newest file is attached');
    Assert.isFalse(doc(p, 'W-9').files[0].willAttach, 'second newest is left out');
    Assert.isFalse(doc(p, 'W-9').files[1].willAttach, 'oldest is left out');
    Integer will = 0;
    for (SendToFinancePreviewController.DocType d : p.documents) {
      for (SendToFinancePreviewController.DocFile f : d.files) {
        if (f.willAttach) {
          will++;
        }
      }
    }
    SalesRecommendationNotifier.Selection s = SalesRecommendationNotifier.selectAttachments(acc.Id);
    Assert.areEqual(s.attachedNames.size(), will, 'agrees with what is attached');
    Assert.areEqual(2, s.skippedNames.size(), 'agrees with what is skipped');
  }

  @IsTest
  static void fileOverTheByteCapIsMarkedNotAttached() {
    Account acc = gatePassingAccount();
    insert file('Big', 'W-9', acc.Id, 10);
    SalesRecommendationNotifier.MAX_BYTES = 8;

    SendToFinancePreviewController.Preview p = preview(acc.Id);

    Assert.isFalse(doc(p, 'W-9').files[0].willAttach, '10 bytes do not fit in 8');
    Assert.isFalse(doc(p, 'W-9').missing, 'still listed as present');
  }

  // about 25 files over the six types (more than the 20 file cap): all listed, 20 attached
  @IsTest
  static void manyFilesAreAllListedAndTheCapAppliesToAttachment() {
    Account acc = gatePassingAccount();
    List<ContentVersion> cvs = new List<ContentVersion>();
    for (Integer i = 0; i < 25; i++) {
      cvs.add(file('Many ' + (i < 10 ? '0' : '') + i, ALL_TYPES[Math.mod(i, 6)], null, 1));
    }
    insert cvs;
    List<ContentDocumentLink> links = new List<ContentDocumentLink>();
    for (ContentVersion cv : [SELECT ContentDocumentId FROM ContentVersion WHERE Title LIKE 'Many %']) {
      links.add(new ContentDocumentLink(LinkedEntityId = acc.Id, ContentDocumentId = cv.ContentDocumentId, ShareType = 'V'));
    }
    insert links;

    SendToFinancePreviewController.Preview p = preview(acc.Id);

    Integer listed = 0;
    Integer will = 0;
    for (SendToFinancePreviewController.DocType d : p.documents) {
      Assert.isFalse(d.missing, d.docType + ' present');
      for (SendToFinancePreviewController.DocFile f : d.files) {
        listed++;
        if (f.willAttach) {
          will++;
        }
      }
    }
    Assert.areEqual(25, listed, 'every file listed');
    Assert.areEqual(20, will, 'only 20 will be attached');
  }

  // ------------------------------------------------------------------ render guard

  @IsTest
  static void renderGuardIsRestoredToItsPreviousValue() {
    Account acc = gatePassingAccount();

    Test.startTest();
    SalesRecommendationNoticeController.renderAllowed = true;
    SendToFinancePreviewController.Preview whenTrue = SendToFinancePreviewController.getPreview(acc.Id);
    Boolean afterTrue = SalesRecommendationNoticeController.renderAllowed;

    SalesRecommendationNoticeController.renderAllowed = false;
    SendToFinancePreviewController.Preview whenFalse = SendToFinancePreviewController.getPreview(acc.Id);
    Boolean afterFalse = SalesRecommendationNoticeController.renderAllowed;
    Test.stopTest();

    Assert.isTrue(whenTrue.canSend && whenFalse.canSend, 'both previews built');
    Assert.isTrue(afterTrue, 'true stays true');
    Assert.isFalse(afterFalse, 'false stays false');
  }
}