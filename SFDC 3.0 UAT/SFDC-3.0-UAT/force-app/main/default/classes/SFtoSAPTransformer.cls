public class SFtoSAPTransformer {
  public static Product2Wrapper transformProduct(Product2 sfProduct) {
    Product2Wrapper sapProduct = new Product2Wrapper();

    // Map Salesforce fields to SAP fields
    sapProduct.VOLUM = sfProduct.Capacity__c;
    //sapProduct.Created_By = sfProduct.CreatedById;
    sapProduct.GLASS_CONTR_WIDTH_DIAMETER_MM = sfProduct.Diameter__c;
    sapProduct.GLASS_CODE = sfProduct.Glass_Type__c;
    sapProduct.GLASS_CONTR_HEIGHT_MM = sfProduct.Height__c;
    //sapProduct.Lastmodify_By = sfProduct.LastModifiedById;
    sapProduct.Division = sfProduct.LoB__c;
    sapProduct.Material_Group = sfProduct.Material_Group__c;
    sapProduct.Material_Group1 = sfProduct.Material_Group_1__c;
    sapProduct.Material_Group2 = sfProduct.Material_Group_2__c;
    sapProduct.Material_Group3 = sfProduct.Material_Group_3__c;
    sapProduct.Material_Group4 = sfProduct.Material_Group_4__c;
    sapProduct.Finish = sfProduct.Neck_Finish__c;
    //sapProduct.Practical_Fill_Capacity = sfProduct.OFC__c;
    sapProduct.Material = sfProduct.ProductCode;
    sapProduct.Ex_Mat_Grp = sfProduct.Family;
    sapProduct.Material_Descr = sfProduct.Name;
    sapProduct.Material_Type = sfProduct.Product_Type__c;
    sapProduct.UOM = sfProduct.QuantityUnitOfMeasure;
    sapProduct.GLASS_CONTR_BODY_SHAPE = sfProduct.Shape__c;
    sapProduct.Gross_Weight = sfProduct.Weight__c;

    return sapProduct;
  }
  // SAP date format YYYYMMDD (no separators); null stays null
  @TestVisible
  private static String toSapDate(Date d) {
    if (d == null) {
      return null;
    }
    return String.valueOf(d.year()).leftPad(4, '0') +
      String.valueOf(d.month()).leftPad(2, '0') +
      String.valueOf(d.day()).leftPad(2, '0');
  }

  // Tax Classification Code picklist values look like "1 - Liable for Taxes"; SAP needs only the code before '-'
  @TestVisible
  private static String taxClassificationCode(String value) {
    if (String.isBlank(value)) {
      return null;
    }
    return value.contains('-') ? value.substringBefore('-').trim() : value.trim();
  }

  public static SAPAccountWrapper transformAccount(Account account) {
    SAPAccountWrapper sapAccount = new SAPAccountWrapper();
    Integer recordtypeSAP;
    String partnerGroupFun;
    if (account.Record_Type_Name__c == 'Entity') {
      recordtypeSAP = 0;
      partnerGroupFun = '';
    } else {
      recordtypeSAP = 1;
    }
    if (
      account.Partner_Function_Grouping__c == 'Branch - Sold To/Bill To/Ship To'
    ) {
      partnerGroupFun = 'BP01';
    } else if (
      account.Partner_Function_Grouping__c == 'Branch - Only Bill To'
    ) {
      partnerGroupFun = 'BP06';
    } else if (
      account.Partner_Function_Grouping__c == 'Branch - Only Ship To'
    ) {
      partnerGroupFun = 'BP05';
    }
    //}
    //Country_Meta_Data__mdt country = [select id,DeveloperName, MasterLabel, QualifiedApiName from Country_Meta_Data__mdt where MasterLabel =: account.Country__c];
    //Region_Meta_Data__mdt region = [select id,DeveloperName, MasterLabel, QualifiedApiName, Mapped_Country__c, Sap_Code__c from Region_Meta_Data__mdt where Mapped_Country__c =:account.Country__c and MasterLabel =:account.Region__c ];
    //List<String> countryRegion = CountryMetadataController.getCountryRegionAPI(account.Country__c, account.Region__c);
    // Map Salesforce fields to SAP fields
    sapAccount.NAME_ORG1 = account.Name;
    sapAccount.ACC_TYPE = recordtypeSAP;
    //sapAccount.CITY1 = account.City__c;
    sapAccount.CITY1 = account.City__c; //Modified for new Address mapping-17/04/25
    //sapAccount.COUNTRY = CountryMetadataController.getCountryAPI(account.Country__c, account.Region__c);
    //sapAccount.COUNTRY = CountryMetadataController.getCountryAPI(account.Country__c, account.Region2__c);
    sapAccount.COUNTRY = account.Country__c; //Modified for new Address mapping-17/04/25
    sapAccount.CUSTOMER_CODE = account.AccountNumber;
    //sapAccount.REGION = CountryMetadataController.getRegionAPI(account.Country__c, account.Region__c);
    //sapAccount.REGION = CountryMetadataController.getRegionAPI(account.Country__c, account.Region2__c);
    sapAccount.STREET = account.Street__c;
    //sapAccount.STREET = account.BillingStreet;  //Modified for new Address mapping-17/04/25
    //String zip_Postal_Code=(account.Zip_Postal_Code__c).replaceAll(',','');
    //String zip_Postal_Code= account.Zip_Postal_Code__c != null?(account.Zip_Postal_Code__c).replaceAll(',',''): Null;
    String zip_Postal_Code = account.Zip_Postal_Code__c != null
      ? (account.Zip_Postal_Code__c).replaceAll(',', '')
      : null; //Modified for new Address mapping-17/04/25
    sapAccount.POST_CODE1 = zip_Postal_Code;
    sapAccount.BP_GROUP = account.Partner_Function_Grouping__c;
    sapAccount.IND_GST = account.GST__c;
    sapAccount.IND_PAN = account.PAN__c;
    sapAccount.EU_VAT = account.VAT_ID__c;
    sapAccount.EU_VAT_CERT = account.VAT_Certificate__c;
    sapAccount.SL_VAT = account.VAT_ID__c;
    sapAccount.SL_SVAT = account.SRI__c;
    sapAccount.Account_Owner_Email_Id = account.Owner.Email;
    sapAccount.TELEPHONE = account.Phone;
    sapAccount.MOBILE = account.Mobile__c;
    sapAccount.ADDRESS1 = account.Address_Line_1__c;
    sapAccount.ADDRESS2 = account.Address_Line_2__c;
    sapAccount.ADDRESS3 = account.Address_Line_3__c;
    sapAccount.CUST_EMAILID = account.Customer_EmailId__c;
    sapAccount.SEARCH_TERM = account.Search_Term_1__c;
    sapAccount.EXP_DATE = toSapDate(account.Document_Expiry_Date__c);
    //New Mapped fields
    sapAccount.REGION = account.Region_Code__c;
    sapAccount.Annual_Volume = account.Annual_Volume__c;
    sapAccount.Category = account.Category__c;
    sapAccount.Customer_Name = account.Customer_Name__c;
    sapAccount.House_Number = account.House_Number__c;
    sapAccount.LOB = account.Line_of_Business__c;
    sapAccount.Freely_Definable_Attribute_1 = account.Freely_Definable_Attribute_1__c;
    sapAccount.Freely_Definable_Attribute_2 = account.Freely_Definable_Attribute_2__c;
    sapAccount.Freely_Definable_Attribute_3 = account.Freely_Definable_Attribute_3__c;
    sapAccount.Transportation_Zone = account.Transportation_Zone__c;
    sapAccount.Tax_Jurisdiction_Code = account.Tax_Jurisdiction_Code__c;
    sapAccount.Tax_Identification_Number = account.Tax_Identification_Number__c;
    sapAccount.DPS_Block = account.DPS_Block__c;
    sapAccount.Storage_term = account.Storage_Terms_SAP__c;
    sapAccount.BP_Type = account.BP_Type__c;
    sapAccount.Customer_Advance_Data = account.Customer_Advance_Data__c;
    sapAccount.Account_Currency = account.CurrencyIsoCode;

    List<ContentDocumentLink> accountAttachments = [
      SELECT
        Id,
        ContentDocument.LatestPublishedVersionId,
        ContentDocument.FileType,
        ContentDocument.ContentSize,
        ContentDocument.Title
      FROM ContentDocumentLink
      WHERE
        LinkedEntityId = :account.Id
        AND ContentDocument.LatestPublishedVersion.ContentSize != NULL
        AND ContentDocument.FileType IN ('PDF', 'XLSX', 'DOCX', 'PPTX')
      //LIMIT 1
    ];

    if (!accountAttachments.isEmpty()) {
      for (ContentDocumentLink link : accountAttachments) {
        ContentVersion contentVersion = [
          SELECT VersionData, FileExtension, ContentVersion__c
          FROM ContentVersion
          WHERE
            Id = :link.ContentDocument.LatestPublishedVersionId
            AND IsLatest = TRUE
          LIMIT 1
        ];

        SAPAccountWrapper.AttachmentWrapper attachment = new SAPAccountWrapper.AttachmentWrapper();
        attachment.File_Name = link.ContentDocument.Title;
        attachment.File_Base64 = EncodingUtil.base64Encode(
          contentVersion.VersionData
        );
        //attachment.File_Type = 'application/' + contentVersion.FileExtension.toLowerCase();
        attachment.File_Type = contentVersion.FileExtension.toLowerCase();
        attachment.Document_Type = contentVersion.ContentVersion__c; // acc-20: document type for SAP DMS
        sapAccount.Attachments.add(attachment);
      }
    }

    // Map Sales Area records of the account
    for (Sales_Area__c salesArea : [
      SELECT
        Id,
        Account__c,
        Payment_Terms__c,
        Sales_Org__c,
        Distribution_Channel__c,
        Division__c,
        Sales_District__c,
        Customer_Group__c,
        Sales_Office__c,
        Sales_Group__c,
        Order_Probability__c,
        Cust_Pricing_Procedure__c,
        Delivery_Priority__c,
        Order_Combination__c,
        Delivering_Plant__c,
        Shipping_Condition__c,
        Invoice_List_Schedule__c,
        Inco_Terms__c,
        Incoterm_Location__c,
        Inco_Terms_Location_ID_1__c,
        Acct_Assignment_Group__c,
        Over_Tolerance__c,
        CurrencyIsoCode,
        Under_Tolerance__c,
        Customer_Group1__c,
        Customer_Group2__c,
        Customer_Group3__c,
        Deactive__c,
        Customer_Group4__c,
        Customer_Group5__c,
        Order_Block__c,
        Delivery_Block__c,
        Billing_Block__c,
        Customer_Classification__c,
        Shipping_Instructions__c,
        Selection_for_Shipping__c,
        Shipping_Mark__c,
        Notify_Party__c,
        Marketing_Notes__c,
        Product_Proposal_Items__c,
        Additional_Terms__c,
        Printed_Doc_Notes_External__c,
        Header_Note_1__c,
        (
          SELECT
            Id,
            Partner_Function__c,
            Sales_Area__c,
            Business_Partner__c,
            Business_Partner__r.AccountNumber,
            BP_User__r.EmployeeNumber,
            Sales_Area__r.Sales_Area_Details__c
          FROM Partner_Functions__r
        )
      FROM Sales_Area__c
      WHERE Account__c = :account.Id
    ]) {
      SalesAreaWrapper sapSalesArea = new SalesAreaWrapper();
      sapSalesArea.Account = salesArea.Account__c;
      sapSalesArea.Payment_Terms = salesArea.Payment_Terms__c;
      sapSalesArea.Sales_Org = salesArea.Sales_Org__c;
      sapSalesArea.Distribution_Channel = salesArea.Distribution_Channel__c;
      sapSalesArea.Division = salesArea.Division__c;
      sapSalesArea.Sales_District = salesArea.Sales_District__c;
      sapSalesArea.Customer_Group = salesArea.Customer_Group__c;
      sapSalesArea.Sales_Office = salesArea.Sales_Office__c;
      sapSalesArea.Sales_Group = salesArea.Sales_Group__c;
      sapSalesArea.Order_Probability = salesArea.Order_Probability__c != null
        ? salesArea.Order_Probability__c.intValue()
        : null;
      sapSalesArea.Cust_Pricing_Procedure = salesArea.Cust_Pricing_Procedure__c;
      sapSalesArea.Delivery_Priority = salesArea.Delivery_Priority__c;
      sapSalesArea.Order_Combination = salesArea.Order_Combination__c;
      sapSalesArea.Delivering_Plant = salesArea.Delivering_Plant__c;
      sapSalesArea.Shipping_Condition = salesArea.Shipping_Condition__c;
      sapSalesArea.Invoice_List_Schedule = salesArea.Invoice_List_Schedule__c;
      sapSalesArea.Inco_Terms = salesArea.Inco_Terms__c;
      sapSalesArea.Incoterm_Location = salesArea.Incoterm_Location__c;
      sapSalesArea.Inco_Terms_Location_ID_1 = salesArea.Inco_Terms_Location_ID_1__c;
      sapSalesArea.Acct_Assignment_Group = salesArea.Acct_Assignment_Group__c;
      sapSalesArea.Over_Tolerance = salesArea.Over_Tolerance__c;
      sapSalesArea.Under_Tolerance = salesArea.Under_Tolerance__c;
      sapSalesArea.Customer_Group1 = salesArea.Customer_Group1__c;
      sapSalesArea.Customer_Group2 = salesArea.Customer_Group2__c;
      sapSalesArea.Customer_Group3 = salesArea.Customer_Group3__c;
      sapSalesArea.Customer_Group4 = salesArea.Customer_Group4__c;
      sapSalesArea.Customer_Group5 = salesArea.Customer_Group5__c;
      sapSalesArea.Billing_Block = salesArea.Billing_Block__c;
      sapSalesArea.Delivery_Block = salesArea.Delivery_Block__c;
      sapSalesArea.Order_Block = salesArea.Order_Block__c;
      sapSalesArea.Sales_Currency = salesArea.CurrencyIsoCode;
      sapSalesArea.Deactive = salesArea.Deactive__c;
      sapSalesArea.Customer_Classification = salesArea.Customer_Classification__c;
      sapSalesArea.Shipping_Instructions = salesArea.Shipping_Instructions__c;
      sapSalesArea.Selection_for_Shipping = salesArea.Selection_for_Shipping__c;
      sapSalesArea.Shipping_Mark = salesArea.Shipping_Mark__c;
      sapSalesArea.Notify_Party = salesArea.Notify_Party__c;
      sapSalesArea.Marketing_Notes = salesArea.Marketing_Notes__c;
      sapSalesArea.Product_Proposal_Items = salesArea.Product_Proposal_Items__c;
      sapSalesArea.Additional_Terms = salesArea.Additional_Terms__c;
      sapSalesArea.Printed_Doc_Notes_External = salesArea.Printed_Doc_Notes_External__c;
      sapSalesArea.Header_Note_1 = salesArea.Header_Note_1__c;

      for (
        Partner_Function__c partnerFunction : salesArea.Partner_Functions__r
      ) {
        SalesAreaWrapper.PartnerFunctionWrapper sapPartnerFunction = new SalesAreaWrapper.PartnerFunctionWrapper();
        sapPartnerFunction.Partner_Function = partnerFunction.Partner_Function__c;
        sapPartnerFunction.Sales_Area = partnerFunction.Sales_Area__r
          ?.Sales_Area_Details__c;
        //sapPartnerFunction.Business_Partner = partnerFunction.Business_Partner__c;
        // SR/SA/A1/CP rows have a person (BP User) as partner: SAP gets the Employee Number instead of the account SAP code
        sapPartnerFunction.Business_Partner_SAP_Code = partnerFunction.BP_User__c != null
          ? partnerFunction.BP_User__r?.EmployeeNumber
          : partnerFunction.Business_Partner__r?.AccountNumber;
        sapSalesArea.PartnerFunctions.add(sapPartnerFunction);
      }
      sapAccount.SalesAreas.add(sapSalesArea);
    }

    // Account-level Output Tax (Configure Output Tax button); records still linked to a Sales Area are not sent
    for (Output_Tax__c outputTax : [
      SELECT
        Id,
        Country_Code__c,
        Country_Desc__c,
        Tax_Condition_Type_Code__c,
        Tax_Classification_Code__c,
        Tax_Condition_Type_Description__c,
        Tax_Description__c
      FROM Output_Tax__c
      WHERE Account__c = :account.Id AND Sales_Area__c = NULL
      ORDER BY Country_Code__c, Tax_Condition_Type_Code__c
    ]) {
      SAPAccountWrapper.OutputTaxWrapper sapOutputTax = new SAPAccountWrapper.OutputTaxWrapper();
      sapOutputTax.Country_Code = outputTax.Country_Code__c;
      sapOutputTax.Country_Desc = outputTax.Country_Desc__c;
      sapOutputTax.Tax_Condition_Type = outputTax.Tax_Condition_Type_Code__c;
      sapOutputTax.Tax_Classification = taxClassificationCode(outputTax.Tax_Classification_Code__c);
      sapOutputTax.Tax_Condition_Type_Desc = outputTax.Tax_Condition_Type_Description__c;
      sapOutputTax.Tax_Description = outputTax.Tax_Description__c;
      sapAccount.OutputTaxes.add(sapOutputTax);
    }

    // Tax Information (Configure Tax Information button)
    for (Tax_Information__c ti : [
      SELECT Id, Tax_Information_Category__c, Tax_Number_Long__c, Tax_Reg_Status__c
      FROM Tax_Information__c
      WHERE Account__c = :account.Id
      ORDER BY Country_Code__c, Tax_Information_Category__c
    ]) {
      SAPAccountWrapper.TaxDetailWrapper taxDetail = new SAPAccountWrapper.TaxDetailWrapper();
      taxDetail.PARTNER = account.AccountNumber;
      taxDetail.TAXTYPE = ti.Tax_Information_Category__c;
      if (String.isNotBlank(ti.Tax_Information_Category__c)
          && ti.Tax_Information_Category__c.endsWith('5')) {
        taxDetail.TAXNUMXL = ti.Tax_Number_Long__c;
        taxDetail.TAXNUM = '';
      } else {
        taxDetail.TAXNUM = ti.Tax_Number_Long__c;
        taxDetail.TAXNUMXL = '';
      }
      taxDetail.TAXSTATUS = ti.Tax_Reg_Status__c;
      sapAccount.Tax_Details.add(taxDetail);
    }

    // Map Company Code Detail records of the account
    for (Company_Code_Detail__c companyCode : [
      SELECT
        Id,
        Account__c,
        Company_Code__c,
        Reconciliation_Account__c,
        Sort_Key__c,
        Record_Payment_History__c,
        Payment_Terms__c,
        All_company_code_blocks__c
      FROM Company_Code_Detail__c
      WHERE Account__c = :account.Id
    ]) {
      SAPAccountWrapper.CompanyCodeWrapper sapCompanyCode = new SAPAccountWrapper.CompanyCodeWrapper();
      sapCompanyCode.Account = companyCode.Account__c;
      sapCompanyCode.Company_Code = companyCode.Company_Code__c;
      sapCompanyCode.Reconciliation_Account = companyCode.Reconciliation_Account__c;
      sapCompanyCode.Sort_Key = companyCode.Sort_Key__c;
      sapCompanyCode.Record_Payment_History = companyCode.Record_Payment_History__c;
      sapCompanyCode.Payment_Terms = companyCode.Payment_Terms__c;
      sapCompanyCode.All_company_code_blocks = companyCode.All_company_code_blocks__c;
      sapAccount.CompanyCodes.add(sapCompanyCode);
    }

    // Map Credit Management Detail records of the account
    for (Credit_Management_Detail__c creditInfo : [
      SELECT
        Id,
        Account__c,
        Credit_Block__c,
        Rules__c,
        Score__c,
        Risk_Class__c,
        Check_Rule__c,
        Credit_Group__c,
        Credit_Segment__c,
        Limit_Defined__c,
        Valid_To__c
      FROM Credit_Management_Detail__c
      WHERE Account__c = :account.Id
    ]) {
      SAPAccountWrapper.CreditInfoWrapper sapCreditInfo = new SAPAccountWrapper.CreditInfoWrapper();
      sapCreditInfo.Account = creditInfo.Account__c;
      sapCreditInfo.Credit_Block = creditInfo.Credit_Block__c;
      sapCreditInfo.Rules = creditInfo.Rules__c;
      // Score__c is Text; SAP stores it space-padded (e.g. "        0")
      sapCreditInfo.Score = creditInfo.Score__c == null
        ? null
        : creditInfo.Score__c.trim();
      sapCreditInfo.Risk_Class = creditInfo.Risk_Class__c;
      sapCreditInfo.Check_Rule = creditInfo.Check_Rule__c;
      sapCreditInfo.Credit_Group = creditInfo.Credit_Group__c;
      sapCreditInfo.Credit_Segment = creditInfo.Credit_Segment__c;
      sapCreditInfo.Limit_Defined = creditInfo.Limit_Defined__c;
      sapCreditInfo.Valid_To = creditInfo.Valid_To__c;
      sapAccount.CreditInfos.add(sapCreditInfo);
    }
    System.debug('SAPJSON: ' + sapAccount);

    return sapAccount;
  }
}