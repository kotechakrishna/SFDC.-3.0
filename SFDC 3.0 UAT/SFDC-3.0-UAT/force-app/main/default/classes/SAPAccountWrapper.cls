public class SAPAccountWrapper {
  public String NAME_ORG1 { get; set; }
  public Integer ACC_TYPE { get; set; }
  public String CITY1 { get; set; }
  public String COUNTRY { get; set; }
  public String CUSTOMER_CODE { get; set; }
  public String REGION { get; set; }
  public String STREET { get; set; }
  public String POST_CODE1 { get; set; }
  public String BP_GROUP { get; set; }
  public String IND_GST { get; set; }
  public String IND_PAN { get; set; }
  public String EU_VAT { get; set; }
  public String EU_VAT_CERT { get; set; }
  public String SL_VAT { get; set; }
  public String SL_SVAT { get; set; }
  public String EXP_DATE { get; set; } // YYYYMMDD
  public String Account_Owner_Email_Id { get; set; }
  public String TELEPHONE { get; set; }
  public String MOBILE { get; set; }
  public String ADDRESS1 { get; set; }
  public String ADDRESS2 { get; set; }
  public String ADDRESS3 { get; set; }
  public String CUST_EMAILID { get; set; }
  public String SEARCH_TERM { get; set; }
  //New Mapped fields
  public Decimal Annual_Volume { get; set; }
  public String Category { get; set; }
  public String Customer_Name { get; set; }
  public String Account_Currency { get; set; }
  //public String FOB_Port { get; set;}
  //public String FOB_Terms { get; set;}
  public String House_Number { get; set; }
  public String LOB { get; set; }
  public String Freely_Definable_Attribute_1 { get; set; }
  public String Freely_Definable_Attribute_2 { get; set; }
  public String Freely_Definable_Attribute_3 { get; set; }
  public String Transportation_Zone { get; set; }
  public String Tax_Jurisdiction_Code { get; set; }
  public String Tax_Identification_Number { get; set; }
  public Boolean DPS_Block { get; set; }
  public String Storage_term { get; set; }
  public String Central_Block { get; set; }
  public String BP_Type { get; set; }
  public Decimal Customer_Advance_Data { get; set; }

  public List<AttachmentWrapper> Attachments { get; set; } //Modified for multiple Attachments
  public List<SalesAreaWrapper> SalesAreas { get; set; }
  public List<CompanyCodeWrapper> CompanyCodes { get; set; }
  public List<CreditInfoWrapper> CreditInfos { get; set; }
  public List<OutputTaxWrapper> OutputTaxes { get; set; } // Account-level Output_Tax__c (Configure Output Tax button)
  public List<TaxDetailWrapper> Tax_Details { get; set; } // Tax_Information__c (Configure Tax Information button)

  public SAPAccountWrapper() {
    this.Attachments = new List<AttachmentWrapper>(); //Added for multiple Attachments
    this.SalesAreas = new List<SalesAreaWrapper>();
    this.CompanyCodes = new List<CompanyCodeWrapper>();
    this.CreditInfos = new List<CreditInfoWrapper>();
    this.OutputTaxes = new List<OutputTaxWrapper>();
    this.Tax_Details = new List<TaxDetailWrapper>();
  }
  // Output_Tax__c
  public class OutputTaxWrapper {
    public String Country_Code { get; set; }
    public String Country_Desc { get; set; }
    public String Tax_Condition_Type { get; set; }
    public String Tax_Classification { get; set; } // code only, e.g. "1" from "1 - Liable for Taxes"
    public String Tax_Condition_Type_Desc { get; set; }
    public String Tax_Description { get; set; }
  }
  public class AttachmentWrapper {
    public String File_Name { get; set; }
    public String File_Base64 { get; set; }
    public String File_Type { get; set; }
    public String Document_Type { get; set; } // acc-20: ContentVersion.ContentVersion__c (e.g. W-9, ST-3, Credit Application)
  }
  // Company_Code_Detail__c
  public class CompanyCodeWrapper {
    public String Account { get; set; }
    public String Company_Code { get; set; }
    public String Reconciliation_Account { get; set; }
    public String Sort_Key { get; set; }
    public Boolean Record_Payment_History { get; set; }
    public String Payment_Terms { get; set; }
    public Boolean All_company_code_blocks { get; set; }
  }
  // Tax_Information__c
  public class TaxDetailWrapper {
    public String PARTNER { get; set; }
    public String TAXTYPE { get; set; }
    public String TAXNUM { get; set; }
    public String TAXNUMXL { get; set; }
    public String TAXSTATUS { get; set; }
  }
  // Credit_Management_Detail__c
  public class CreditInfoWrapper {
    public String Account { get; set; }
    public Boolean Credit_Block { get; set; }
    public String Rules { get; set; }
    public String Score { get; set; }
    public String Risk_Class { get; set; }
    public String Check_Rule { get; set; }
    public String Credit_Group { get; set; }
    public String Credit_Segment { get; set; }
    public Decimal Limit_Defined { get; set; }
    public Date Valid_To { get; set; }
  }
}