@isTest
private class SFtoSAPTransformerTest {
  @testSetup
  static void setupData() {
    // Country__c is a required restricted picklist; use the first active value of the org
    String country;
    for (
      Schema.PicklistEntry entry : Account.Country__c.getDescribe()
        .getPicklistValues()
    ) {
      if (entry.isActive()) {
        country = entry.getValue();
        break;
      }
    }
    Account acc = new Account(
      Name = 'Test Company',
      AccountNumber = '123456',
      Country__c = country,
      Zip_Postal_Code__c = '403,001'
    );
    insert acc;
  }

  // Queries every Account field read by SFtoSAPTransformer.transformAccount
  private static Account getAccount() {
    return [
      SELECT
        Id,
        Name,
        Record_Type_Name__c,
        Partner_Function_Grouping__c,
        BillingCity,
        Country__c,
        AccountNumber,
        Region_Code__c,
        BillingStreet,
        BillingPostalCode,
        GST__c,
        PAN__c,
        VAT_ID__c,
        VAT_Certificate__c,
        SRI__c,
        Owner.Email,
        Phone,
        Mobile__c,
        Address_Line_1__c,
        Address_Line_2__c,
        Address_Line_3__c,
        Customer_EmailId__c,
        Search_Term_1__c,
        Document_Expiry_Date__c,
        Annual_Volume__c,
        BP_Type__c,
        Category__c,
        City__c,
        CurrencyIsoCode,
        Customer_Advance_Data__c,
        Customer_Name__c,
        DPS_Block__c,
        Freely_Definable_Attribute_1__c,
        Freely_Definable_Attribute_2__c,
        Freely_Definable_Attribute_3__c,
        House_Number__c,
        Line_of_Business__c,
        Storage_Terms_SAP__c,
        Street__c,
        Tax_Identification_Number__c,
        Tax_Jurisdiction_Code__c,
        Transportation_Zone__c,
        Zip_Postal_Code__c
      FROM Account
      LIMIT 1
    ];
  }

  private static Sales_Area__c buildSalesArea(Id accountId) {
    return new Sales_Area__c(
      Account__c = accountId,
      Payment_Terms__c = '0001',
      Sales_Org__c = '2100',
      Distribution_Channel__c = '01',
      Division__c = '00',
      Sales_District__c = 'Z001',
      Customer_Group__c = '01',
      Sales_Office__c = '2100',
      Sales_Group__c = 'S01',
      Order_Probability__c = 100,
      Cust_Pricing_Procedure__c = '1',
      Delivery_Priority__c = '01',
      Order_Combination__c = true,
      Delivering_Plant__c = '4110',
      Shipping_Condition__c = '01',
      Invoice_List_Schedule__c = '01',
      Inco_Terms__c = 'CFR',
      Incoterm_Location__c = 'BALTIMORE',
      Inco_Terms_Location_ID_1__c = 'LOC1',
      Customer_Group1__c = 'PH',
      Customer_Group2__c = 'SPL',
      Acct_Assignment_Group__c = '01',
      Over_Tolerance__c = 10.5,
      Under_Tolerance__c = 5.25,
      Customer_Group3__c = 'A',
      Customer_Group4__c = 'MD',
      Customer_Group5__c = 'CG5'
    );
  }

  @isTest
  static void testTransformAccountWithSalesAreas() {
    Account acc = getAccount();
    // Account + Sales Org + Distribution Channel + Division must be unique per Sales Area
    Sales_Area__c secondSalesArea = buildSalesArea(acc.Id);
    secondSalesArea.Sales_Org__c = '1100';
    secondSalesArea.Sales_Office__c = '1100'; // dependent on Sales_Org__c
    secondSalesArea.Sales_Group__c = 'I01'; // dependent on Sales_Office__c
    Sales_Area__c firstSalesArea = buildSalesArea(acc.Id);
    // The Sales Area After Save flow creates BP/SP/SH/PY for each; remove them from the second one
    insert new List<Sales_Area__c>{ firstSalesArea, secondSalesArea };
    delete [
      SELECT Id
      FROM Partner_Function__c
      WHERE Sales_Area__c = :secondSalesArea.Id
    ];

    Test.startTest();
    SAPAccountWrapper result = SFtoSAPTransformer.transformAccount(acc);
    Test.stopTest();

    System.assertEquals(
      'Test Company',
      result.NAME_ORG1,
      'Account name should be mapped'
    );
    System.assertEquals(
      '403001',
      result.POST_CODE1,
      'Commas should be removed from postal code'
    );
    System.assertEquals(
      2,
      result.SalesAreas.size(),
      'Both sales areas should be mapped'
    );

    SalesAreaWrapper salesArea;
    SalesAreaWrapper otherSalesArea;
    for (SalesAreaWrapper wrapper : result.SalesAreas) {
      if (wrapper.Sales_Org == '2100') {
        salesArea = wrapper;
      } else {
        otherSalesArea = wrapper;
      }
    }
    System.assertNotEquals(
      null,
      salesArea,
      'Sales area for sales org 2100 should be mapped'
    );
    System.assertEquals(
      0,
      otherSalesArea.PartnerFunctions.size(),
      'Sales area without partner functions should have an empty list'
    );
    System.assertEquals(
      4,
      salesArea.PartnerFunctions.size(),
      'All default partner functions should be mapped'
    );

    SalesAreaWrapper.PartnerFunctionWrapper soldTo;
    for (
      SalesAreaWrapper.PartnerFunctionWrapper wrapper : salesArea.PartnerFunctions
    ) {
      if (wrapper.Partner_Function == 'SP') {
        soldTo = wrapper;
      }
    }
    System.assertNotEquals(
      null,
      soldTo,
      'Sold-to partner function should be mapped'
    );
    // Partner functions carry the sales area key (e.g. "2100 / 01 / 00"), not the record Id
    System.assertEquals(
      [
        SELECT Sales_Area_Details__c
        FROM Sales_Area__c
        WHERE Id = :firstSalesArea.Id
      ]
      .Sales_Area_Details__c,
      soldTo.Sales_Area
    );
    System.assertEquals('123456', soldTo.Business_Partner_SAP_Code);
    System.assertEquals(acc.Id, salesArea.Account);
    System.assertEquals('0001', salesArea.Payment_Terms);
    System.assertEquals('2100', salesArea.Sales_Org);
    System.assertEquals('01', salesArea.Distribution_Channel);
    System.assertEquals('00', salesArea.Division);
    System.assertEquals('Z001', salesArea.Sales_District);
    System.assertEquals('01', salesArea.Customer_Group);
    System.assertEquals('2100', salesArea.Sales_Office);
    System.assertEquals('S01', salesArea.Sales_Group);
    System.assertEquals(100, salesArea.Order_Probability);
    System.assertEquals('1', salesArea.Cust_Pricing_Procedure);
    System.assertEquals('01', salesArea.Delivery_Priority);
    System.assertEquals(true, salesArea.Order_Combination);
    System.assertEquals('4110', salesArea.Delivering_Plant);
    System.assertEquals('01', salesArea.Shipping_Condition);
    System.assertEquals('01', salesArea.Invoice_List_Schedule);
    System.assertEquals('CFR', salesArea.Inco_Terms);
    System.assertEquals('BALTIMORE', salesArea.Incoterm_Location);
    System.assertEquals('LOC1', salesArea.Inco_Terms_Location_ID_1);
    System.assertEquals('PH', salesArea.Customer_Group1);
    System.assertEquals('SPL', salesArea.Customer_Group2);
    System.assertEquals('01', salesArea.Acct_Assignment_Group);
    System.assertEquals(10.5, salesArea.Over_Tolerance);
    System.assertEquals(5.25, salesArea.Under_Tolerance);
    System.assertEquals('A', salesArea.Customer_Group3);
    System.assertEquals('MD', salesArea.Customer_Group4);
    System.assertEquals('CG5', salesArea.Customer_Group5);
  }

  @isTest
  static void testTransformAccountWithoutSalesAreasWithAttachment() {
    Account acc = getAccount();
    ContentVersion version = new ContentVersion(
      Title = 'Test Document',
      PathOnClient = 'TestDocument.pdf',
      VersionData = Blob.valueOf('Test content')
    );
    insert version;
    Id documentId = [
      SELECT ContentDocumentId
      FROM ContentVersion
      WHERE Id = :version.Id
    ]
    .ContentDocumentId;
    insert new ContentDocumentLink(
      LinkedEntityId = acc.Id,
      ContentDocumentId = documentId,
      ShareType = 'V'
    );

    Test.startTest();
    SAPAccountWrapper result = SFtoSAPTransformer.transformAccount(acc);
    Test.stopTest();

    System.assertNotEquals(
      null,
      result.SalesAreas,
      'Sales areas list should be initialized'
    );
    System.assertEquals(
      0,
      result.SalesAreas.size(),
      'No sales areas should be mapped'
    );
    System.assertEquals(
      0,
      result.CompanyCodes.size(),
      'No company codes should be mapped'
    );
    System.assertEquals(
      0,
      result.CreditInfos.size(),
      'No credit info should be mapped'
    );
    System.assertEquals(
      1,
      result.Attachments.size(),
      'Attachment should be mapped'
    );
    System.assertEquals('Test Document', result.Attachments[0].File_Name);
    System.assertEquals('pdf', result.Attachments[0].File_Type);
  }

  // acc-20: typed file -> Document_Type; untyped -> null
  @isTest
  static void testTransformAccountAttachmentCarriesDocumentType() {
    Account acc = getAccount();
    ContentVersion typed = new ContentVersion(
      Title = 'W9 Form',
      PathOnClient = 'W9.pdf',
      VersionData = Blob.valueOf('w9 content'),
      ContentVersion__c = 'W-9',
      FirstPublishLocationId = acc.Id
    );
    insert typed;

    Test.startTest();
    SAPAccountWrapper result = SFtoSAPTransformer.transformAccount(acc);
    Test.stopTest();

    Assert.areEqual(1, result.Attachments.size(), 'One attachment expected');
    Assert.areEqual(
      'W-9',
      result.Attachments[0].Document_Type,
      'Document_Type should carry ContentVersion__c'
    );
  }

  @isTest
  static void testTransformAccountUntypedAttachmentHasNullDocumentType() {
    Account acc = getAccount();
    insert new ContentVersion(
      Title = 'Plain Doc',
      PathOnClient = 'Plain.pdf',
      VersionData = Blob.valueOf('plain content'),
      FirstPublishLocationId = acc.Id
    );

    Test.startTest();
    SAPAccountWrapper result = SFtoSAPTransformer.transformAccount(acc);
    Test.stopTest();

    Assert.areEqual(1, result.Attachments.size(), 'One attachment expected');
    Assert.isNull(
      result.Attachments[0].Document_Type,
      'Untyped file should have null Document_Type'
    );
  }

  @isTest
  static void testTransformAccountExpiryDateIsSapFormat() {
    Account acc = getAccount();
    acc.Document_Expiry_Date__c = Date.newInstance(2027, 3, 5);

    Test.startTest();
    SAPAccountWrapper result = SFtoSAPTransformer.transformAccount(acc);
    Test.stopTest();

    Assert.areEqual('20270305', result.EXP_DATE, 'Expiry date must be YYYYMMDD');
    Assert.isTrue(
      JSON.serialize(result).contains('"EXP_DATE":"20270305"'),
      'Payload must carry the date without separators'
    );
  }

  @isTest
  static void testTransformAccountBlankExpiryDateStaysNull() {
    Account acc = getAccount();
    acc.Document_Expiry_Date__c = null;

    Test.startTest();
    SAPAccountWrapper result = SFtoSAPTransformer.transformAccount(acc);
    Test.stopTest();

    Assert.isNull(result.EXP_DATE, 'Blank expiry date should stay null');
  }

  @isTest
  static void testTransformAccountWithBlankOrderProbability() {
    Account acc = getAccount();
    Sales_Area__c salesArea = buildSalesArea(acc.Id);
    salesArea.Order_Probability__c = null;
    insert salesArea;

    Test.startTest();
    SAPAccountWrapper result = SFtoSAPTransformer.transformAccount(acc);
    Test.stopTest();

    System.assertEquals(1, result.SalesAreas.size());
    System.assertEquals(
      null,
      result.SalesAreas[0].Order_Probability,
      'Blank order probability should stay null'
    );
  }

  @isTest
  static void testTransformAccountWithCompanyCodeAndCreditInfo() {
    Account acc = getAccount();
    insert new Company_Code_Detail__c(
      Account__c = acc.Id,
      Company_Code__c = '1100',
      Reconciliation_Account__c = '0002810910',
      Sort_Key__c = '001',
      Record_Payment_History__c = true,
      Payment_Terms__c = '0001'
    );
    insert new Credit_Management_Detail__c(
      Account__c = acc.Id,
      Credit_Block__c = true,
      Rules__c = 'B2B-EXIST',
      Score__c = '75',
      Risk_Class__c = 'A',
      Check_Rule__c = '03',
      Credit_Group__c = '3',
      Credit_Segment__c = '0000',
      Limit_Defined__c = 150000.125,
      Valid_To__c = Date.newInstance(2027, 12, 31)
    );

    Test.startTest();
    SAPAccountWrapper result = SFtoSAPTransformer.transformAccount(acc);
    Test.stopTest();

    System.assertEquals(
      1,
      result.CompanyCodes.size(),
      'Company code should be mapped'
    );
    SAPAccountWrapper.CompanyCodeWrapper companyCode = result.CompanyCodes[0];
    System.assertEquals(acc.Id, companyCode.Account);
    System.assertEquals('1100', companyCode.Company_Code);
    System.assertEquals('0002810910', companyCode.Reconciliation_Account);
    System.assertEquals('001', companyCode.Sort_Key);
    System.assertEquals(true, companyCode.Record_Payment_History);
    System.assertEquals('0001', companyCode.Payment_Terms);

    System.assertEquals(
      1,
      result.CreditInfos.size(),
      'Credit info should be mapped'
    );
    SAPAccountWrapper.CreditInfoWrapper creditInfo = result.CreditInfos[0];
    System.assertEquals(acc.Id, creditInfo.Account);
    System.assertEquals(true, creditInfo.Credit_Block);
    System.assertEquals('B2B-EXIST', creditInfo.Rules);
    System.assertEquals('75', creditInfo.Score);
    System.assertEquals('A', creditInfo.Risk_Class);
    System.assertEquals('03', creditInfo.Check_Rule);
    System.assertEquals('3', creditInfo.Credit_Group);
    System.assertEquals('0000', creditInfo.Credit_Segment);
    System.assertEquals(150000.125, creditInfo.Limit_Defined);
    System.assertEquals(Date.newInstance(2027, 12, 31), creditInfo.Valid_To);
  }

  @isTest
  static void testTransformProduct() {
    Product2 product = new Product2(
      Name = 'Test Bottle',
      ProductCode = 'MAT-001',
      Family = 'Glass'
    );

    Test.startTest();
    Product2Wrapper result = SFtoSAPTransformer.transformProduct(product);
    Test.stopTest();

    System.assertEquals('Test Bottle', result.Material_Descr);
    System.assertEquals('MAT-001', result.Material);
  }

  @isTest
  static void testStorageTermComesFromStorageTermsSapPicklist() {
    Account acc = getAccount();
    // Different values: the wrapper must follow the picklist, not the legacy text field
    acc.put('Storage_term__c', 'LEGACY-TEXT');
    acc.Storage_Terms_SAP__c = '090-DAY';

    Test.startTest();
    SAPAccountWrapper result = SFtoSAPTransformer.transformAccount(acc);
    Test.stopTest();

    Assert.areEqual('090-DAY', result.Storage_term, 'Storage_term is sent from Storage_Terms_SAP__c');
  }

  @isTest
  static void testTransformAccountWithOutputTaxes() {
    Account acc = getAccount();
    Sales_Area__c salesArea = buildSalesArea(acc.Id);
    insert salesArea;
    insert new List<Output_Tax__c>{
      // Account level (Configure Output Tax button): sent
      new Output_Tax__c(
        Account__c = acc.Id,
        Country_Code__c = 'IT',
        Country_Desc__c = 'Italy',
        Tax_Condition_Type_Code__c = 'LCIT',
        Tax_Classification_Code__c = '1 - Check License',
        Tax_Condition_Type_Description__c = 'License Italy',
        Tax_Description__c = 'Check License'
      ),
      // Old record still linked to a Sales Area: not sent
      new Output_Tax__c(
        Account__c = acc.Id,
        Sales_Area__c = salesArea.Id,
        Country_Code__c = 'FR',
        Tax_Condition_Type_Code__c = 'LCFR',
        Tax_Classification_Code__c = '1 - Check License'
      )
    };

    Test.startTest();
    SAPAccountWrapper result = SFtoSAPTransformer.transformAccount(acc);
    Test.stopTest();

    System.assertEquals(1, result.OutputTaxes.size(), 'Only Account-level Output Tax is sent');
    SAPAccountWrapper.OutputTaxWrapper tax = result.OutputTaxes[0];
    System.assertEquals('IT', tax.Country_Code);
    System.assertEquals('Italy', tax.Country_Desc);
    System.assertEquals('LCIT', tax.Tax_Condition_Type);
    System.assertEquals('1', tax.Tax_Classification, 'Only the code before - is sent');
    System.assertEquals('License Italy', tax.Tax_Condition_Type_Desc);
    System.assertEquals('Check License', tax.Tax_Description);
    String body = JSON.serialize(result);
    System.assert(body.contains('"OutputTaxes":[{'), 'Output Taxes are sent at Account level');
    System.assert(!JSON.serialize(result.SalesAreas).contains('OutputTaxes'), 'Sales Areas no longer carry Output Taxes');
  }

  // SR / SA / A1 / CP: the partner is a person (BP User); SAP gets the User's Employee Number as partner code
  @isTest
  static void testBpUserPartnerSendsEmployeeNumber() {
    Account acc = getAccount();
    User rep = new User(Id = UserInfo.getUserId(), EmployeeNumber = 'EMP-1001');
    System.runAs(new User(Id = UserInfo.getUserId())) {
      update rep;
    }
    Sales_Area__c salesArea = buildSalesArea(acc.Id);
    insert salesArea;
    insert new Partner_Function__c(Sales_Area__c = salesArea.Id, Partner_Function__c = 'SR', BP_User__c = rep.Id);

    Test.startTest();
    SAPAccountWrapper result = SFtoSAPTransformer.transformAccount(acc);
    Test.stopTest();

    Map<String, String> codeByFunction = new Map<String, String>();
    for (SalesAreaWrapper.PartnerFunctionWrapper pf : result.SalesAreas[0].PartnerFunctions) {
      codeByFunction.put(pf.Partner_Function, pf.Business_Partner_SAP_Code);
    }
    System.assertEquals('EMP-1001', codeByFunction.get('SR'), 'Sales Rep sends the Employee Number');
    System.assertEquals('123456', codeByFunction.get('SP'), 'Account partners still send the account SAP code');
  }

  @isTest
  static void testTaxClassificationCode() {
    System.assertEquals('0', SFtoSAPTransformer.taxClassificationCode('0 - Tax Exempt'));
    System.assertEquals('2', SFtoSAPTransformer.taxClassificationCode('2 - Zona Franca - ICMS'));
    System.assertEquals('1', SFtoSAPTransformer.taxClassificationCode(' 1 '));
    System.assertEquals(null, SFtoSAPTransformer.taxClassificationCode(''));
  }

  @isTest
  static void testTaxDetailsMapping() {
    Account acc = getAccount();

    // Create Tax Information records
    List<Tax_Information__c> taxInfos = new List<Tax_Information__c>{
      new Tax_Information__c(
        Account__c = acc.Id,
        Tax_Information_Category__c = 'IN3',
        Category_Name__c = 'India: GST Identification Number(GSTIN)',
        Tax_Number_Long__c = '24ABCDE1234F1Z5',
        Tax_Reg_Status__c = 'PRA',
        Country_Code__c = 'IN',
        Unique_Key__c = acc.AccountNumber + '_IN3'
      ),
      new Tax_Information__c(
        Account__c = acc.Id,
        Tax_Information_Category__c = 'IN1',
        Category_Name__c = 'India: Tax Number 1',
        Tax_Number_Long__c = 'ABCDE1234F',
        Tax_Reg_Status__c = 'NOR',
        Country_Code__c = 'IN',
        Unique_Key__c = acc.AccountNumber + '_IN1'
      ),
      new Tax_Information__c(
        Account__c = acc.Id,
        Tax_Information_Category__c = 'IN5',
        Category_Name__c = 'India: Tax Identification Number (TIN)',
        Tax_Number_Long__c = 'TIN1234567890ABCDEFGHIJKLMNOPQRSTUVWXYZ1234567890ABCDEFGH',
        Tax_Reg_Status__c = 'PRA',
        Country_Code__c = 'IN',
        Unique_Key__c = acc.AccountNumber + '_IN5'
      )
    };
    insert taxInfos;

    Test.startTest();
    SAPAccountWrapper result = SFtoSAPTransformer.transformAccount(acc);
    Test.stopTest();

    System.assertEquals(3, result.Tax_Details.size(), 'Should have 3 Tax Detail entries');

    // Find each tax detail by TAXTYPE
    Map<String, SAPAccountWrapper.TaxDetailWrapper> byType = new Map<String, SAPAccountWrapper.TaxDetailWrapper>();
    for (SAPAccountWrapper.TaxDetailWrapper td : result.Tax_Details) {
      byType.put(td.TAXTYPE, td);
    }

    // Non-5 category (IN3): value in TAXNUM, TAXNUMXL empty
    SAPAccountWrapper.TaxDetailWrapper tdIN3 = byType.get('IN3');
    System.assertEquals(acc.AccountNumber, tdIN3.PARTNER, 'PARTNER should be AccountNumber');
    System.assertEquals('24ABCDE1234F1Z5', tdIN3.TAXNUM, 'IN3 TAXNUM should have the value');
    System.assertEquals('', tdIN3.TAXNUMXL, 'IN3 TAXNUMXL should be empty');

    // Non-5 category (IN1): value in TAXNUM, TAXNUMXL empty
    SAPAccountWrapper.TaxDetailWrapper tdIN1 = byType.get('IN1');
    System.assertEquals('ABCDE1234F', tdIN1.TAXNUM, 'IN1 TAXNUM should have the value');
    System.assertEquals('', tdIN1.TAXNUMXL, 'IN1 TAXNUMXL should be empty');

    // Category ending with 5 (IN5): value in TAXNUMXL, TAXNUM empty
    SAPAccountWrapper.TaxDetailWrapper tdIN5 = byType.get('IN5');
    System.assertEquals(acc.AccountNumber, tdIN5.PARTNER, 'IN5 PARTNER should be AccountNumber');
    System.assertEquals('', tdIN5.TAXNUM, 'IN5 TAXNUM should be empty');
    System.assertEquals('TIN1234567890ABCDEFGHIJKLMNOPQRSTUVWXYZ1234567890ABCDEFGH', tdIN5.TAXNUMXL, 'IN5 TAXNUMXL should have the value');

    String body = JSON.serialize(result);
    System.assert(body.contains('"Tax_Details"'), 'Tax_Details should be in the JSON payload');
    System.assert(body.contains('"PARTNER"'), 'PARTNER field should be in JSON');
    System.assert(body.contains('"TAXTYPE"'), 'TAXTYPE field should be in JSON');
    System.assert(body.contains('"TAXNUM"'), 'TAXNUM field should be in JSON');
    System.assert(body.contains('"TAXNUMXL"'), 'TAXNUMXL field should be in JSON');
    System.assert(body.contains('"TAXSTATUS"'), 'TAXSTATUS field should be in JSON');
  }
}