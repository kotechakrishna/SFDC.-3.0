// NpdRfqStatusWrapper: Typed request/response wrapper for the SAP RFQ status service.
// Mirrors the SAP RFC web service ZGBSDWS_SFDC_RFQ_STATUS (function module ZGBSDFM_SFDC_RFQ_STATUS),
// called through CPI. SAP element names are kept verbatim as JSON keys (same convention as
// CustomerMaterialInfoWrapper). Used by the on-open status display (LWC) and the daily NPD stage batch.
// One-way, SAP -> Salesforce only: RFQ/feasibility statuses, dates and the NPD stage are owned by SAP and
// are never changed in Salesforce or sent back to SAP. The request carries search keys only.
// Table parameters follow the RFC shape <TABLE><item>...</item></TABLE> -> {"TABLE": {"item": [...]}}.
// Until CPI confirms that tables are always sent as arrays, the service must accept a single
// object in place of an "item" list (parse untyped and normalize, as CustomerMaterialInfoService does).
public class NpdRfqStatusWrapper {
  // Request payload: ZGBSDFM_SFDC_RFQ_STATUS
  // Serialize with JSON.serialize(request, true) so unset fields are not sent (SAP requirement).
  public class RfqStatusRequest {
    public FilterTable IT_FILTER;
    public String I_ERDAT_FROM; // date10 YYYY-MM-DD, optional - RFQ creation date from
    public String I_ERDAT_TO; // date10 YYYY-MM-DD, optional - RFQ creation date to
  }

  public class FilterTable {
    // One item per RFQ. Fields within one item are combined with AND in SAP.
    public List<FilterItem> item;
  }

  // One row of IT_FILTER: xsd:complexType ZGBSDS_SFDC_RFQ_FILTER.
  // Salesforce sends RFQ_ID, SALES_ORG and DIVISION; the rest are optional search keys.
  // Creation date is not a filter field; use I_ERDAT_FROM / I_ERDAT_TO on the request instead.
  public class FilterItem {
    public String OPP_CODE; // char20 - Opportunity code = Salesforce Opportunity record Id (sent by NdpTransformer)
    public String OPP_NAME; // char60 - Opportunity name = PGP number PGP-XXXXXXX-YEAR (Opportunity.Opportunity_Id__c)
    public String RFQ_ID; // char10 - RFQ number (SAP adds leading zeros)
    public String ERNAM; // char12 - Created by
    public String ERZET; // time   - Entry time HH:MM:SS
    public String TRAN_TYPE; // char4  - Transaction type (ZNPD, ZEPM, ZPCK, ZQAC, ZBUS)
    public String RFQ_STATUS; // char1  - RFQ status code
    public String SALES_ORG; // char4  - Sales organization (Opportunity.Sales_Org__c)
    public String DIVISION; // char2  - Division (Opportunity.Division__c)
    public String CUSTOMER; // char10 - Customer number (SAP adds leading zeros)
    public String SHIP_TO; // char10 - Ship-to party (SAP adds leading zeros)
  }

  // Response payload: ZGBSDFM_SFDC_RFQ_STATUSResponse
  public class RfqStatusResponse {
    public RfqStatusTable ET_RFQ_STATUS;
    public ReturnTable ET_RETURN;
  }

  public class RfqStatusTable {
    public List<RfqStatus> item;
  }

  public class ReturnTable {
    public List<ReturnMessage> item;
  }

  // One row of ET_RETURN (overall result): xsd:complexType BAPIRET2.
  // BAPIRET2 NUMBER (numeric3) and SYSTEM (char10) are Apex reserved words and are not mapped;
  // JSON.deserialize ignores them.
  public class ReturnMessage {
    @AuraEnabled
    public String TYPE; // char1   - S = records returned, I = no opportunity found, E = no search value given
    @AuraEnabled
    public String ID; // char20  - Message class
    @AuraEnabled
    public String MESSAGE; // char220 - Message text
    @AuraEnabled
    public String LOG_NO; // char20
    @AuraEnabled
    public String LOG_MSG_NO; // numeric6
    @AuraEnabled
    public String MESSAGE_V1; // char50
    @AuraEnabled
    public String MESSAGE_V2; // char50
    @AuraEnabled
    public String MESSAGE_V3; // char50
    @AuraEnabled
    public String MESSAGE_V4; // char50
    @AuraEnabled
    public String PARAMETER; // char32
    @AuraEnabled
    public Integer ROW; // int
    @AuraEnabled
    public String FIELD; // char30
  }

  // One row of ET_RFQ_STATUS: one opportunity with its RFQ and feasibilities.
  // Status fields carry the SAP status TEXT (e.g. "Feasibility in Progress"), not the SAP code: CPI maps the
  // code to its text and sends it in the status field itself (agreed with CPI 2026-11-13). There are no *_TXT fields.
  public class RfqStatus {
    @AuraEnabled
    public String OPP_NAME; // char60 - PGP number PGP-XXXXXXX-YEAR (Opportunity.Opportunity_Id__c)
    @AuraEnabled
    public String OPP_CODE; // char20 - Salesforce Opportunity record Id
    @AuraEnabled
    public String RFQ_ID; // char10 - RFQ number
    @AuraEnabled
    public String RFQ_STATUS; // RFQ status text (e.g. Business Awarded, Hold, RFQ Dropped); read by the NPD_Stage_Rule__mdt rules
    @AuraEnabled
    public String DRAW_REQ; // char1  - Drawing required (Y/N)
    @AuraEnabled
    public String DRAW_DMS; // char25 - Drawing DMS number
    @AuraEnabled
    public String DECO_REQ; // char1  - Decoration required
    @AuraEnabled
    public String SAMPLE_REQ_YN; // char1  - Sample required (Y/N)
    // Row information, e.g. "No RFQ created yet for this opportunity",
    // "RFQ details not found in SAP", "No feasibility created yet for this RFQ" (char220)
    @AuraEnabled
    public String MESSAGE;
    @AuraEnabled
    public FeasibilityTable FEASIBILITY;
    // SAP NPD stage plan of the RFQ (9 stages per feasibility, e.g. FEASIBILITY .. SAMPLE APPROVAL)
    @AuraEnabled
    public StageTable STAGES;

    // Value of a SAP field of this RFQ row by SAP name (case-insensitive); used by NpdStageResolver for
    // NPD_Stage_Rule__mdt.SAP_Field__c / Applies_When_Field__c. Whitelisted: unknown field -> null.
    // Methods are not serialized, so nothing here reaches the LWC.
    public String getValue(String field) {
      if (field == null) {
        return null;
      }
      String value;
      switch on field.trim().toUpperCase() {
        when 'RFQ_ID' {
          value = RFQ_ID;
        }
        when 'RFQ_STATUS' {
          value = RFQ_STATUS;
        }
        when 'DRAW_REQ' {
          value = DRAW_REQ;
        }
        when 'DECO_REQ' {
          value = DECO_REQ;
        }
        when 'SAMPLE_REQ_YN' {
          value = SAMPLE_REQ_YN;
        }
        when 'DRAW_DMS' {
          value = DRAW_DMS;
        }
        when 'OPP_CODE' {
          value = OPP_CODE;
        }
        when 'OPP_NAME' {
          value = OPP_NAME;
        }
        when else {
          value = null;
        }
      }
      return value;
    }
  }

  public class FeasibilityTable {
    @AuraEnabled
    public List<Feasibility> item;
  }

  // One feasibility of the RFQ (deleted feasibilities are not sent).
  // Status fields carry the SAP status text; dates are date10 (YYYY-MM-DD) or char8 (YYYYMMDD).
  // FEASB_STATUS is the name in the CPI response sheet; the WSDL name FEAS_STATUS is accepted too
  // (NpdRfqStatusService renames it while parsing).
  public class Feasibility {
    @AuraEnabled
    public String FEASB; // char14 - Feasibility request number
    @AuraEnabled
    public String FEASB_STATUS; // Feasibility request status
    @AuraEnabled
    public String FEAS_DATE;
    @AuraEnabled
    public String DECO_STATUS; // Decoration variant status
    @AuraEnabled
    public String DECO_DATE;
    @AuraEnabled
    public String DRW_STATUS; // Drawing status
    @AuraEnabled
    public String DRW_DATE;
    @AuraEnabled
    public String PACK_STATUS; // Packing spec status
    @AuraEnabled
    public String PACK_DATE;
    @AuraEnabled
    public String PACK_FEAS_STAT; // Packing feasibility status
    @AuraEnabled
    public String PACK_FEAS_DATE;
    @AuraEnabled
    public String COST_STATUS; // Costing status
    @AuraEnabled
    public String COST_DATE;
    @AuraEnabled
    public String DECO_COST_STATUS; // Decoration costing status

    // Value of a SAP field of this feasibility by SAP name (case-insensitive); used by NpdStageResolver for
    // NPD_Stage_Rule__mdt rules of level Feasibility. Whitelisted (status fields only): unknown field -> null.
    public String getValue(String field) {
      if (field == null) {
        return null;
      }
      String value;
      switch on field.trim().toUpperCase() {
        when 'FEASB' {
          value = FEASB;
        }
        when 'FEASB_STATUS' {
          value = FEASB_STATUS;
        }
        when 'DECO_STATUS' {
          value = DECO_STATUS;
        }
        when 'DRW_STATUS' {
          value = DRW_STATUS;
        }
        when 'PACK_STATUS' {
          value = PACK_STATUS;
        }
        when 'PACK_FEAS_STAT' {
          value = PACK_FEAS_STAT;
        }
        when 'COST_STATUS' {
          value = COST_STATUS;
        }
        when 'DECO_COST_STATUS' {
          value = DECO_COST_STATUS;
        }
        when else {
          value = null;
        }
      }
      return value;
    }
  }

  public class StageTable {
    @AuraEnabled
    public List<Stage> item;
  }

  // One row of STAGES: one SAP NPD stage of one feasibility. Dates are YYYY-MM-DD, '0000-00-00' = not set.
  // SAP STATUS is COMPLETED or IN PROGRESS. EFFECTIVE_STATUS is not sent by SAP: NpdSapStageService fills it
  // (Completed / In Progress / Not Started; a stage before a COMPLETED stage counts as Completed).
  public class Stage {
    @AuraEnabled
    public String FEASB; // Feasibility request number
    @AuraEnabled
    public String SAM_NUM; // Sample number (e.g. S01)
    @AuraEnabled
    public String STAGE_SEQ; // 01 .. 09
    @AuraEnabled
    public String STAGE_NAME;
    @AuraEnabled
    public String PLAN_START;
    @AuraEnabled
    public String PLAN_END;
    @AuraEnabled
    public String ACT_START;
    @AuraEnabled
    public String ACT_END;
    @AuraEnabled
    public String LEAD_TIME;
    @AuraEnabled
    public String STATUS;
    @AuraEnabled
    public String EFFECTIVE_STATUS;
  }

  // Result returned to the LWC and the batch. Same shape as SAPResponseWrapper
  // (statusCode / message / responseBody / payload) plus the parsed SAP result.
  public class Result {
    @AuraEnabled
    public Integer statusCode;
    @AuraEnabled
    public String message;
    // Apex only (not exposed to the LWC): raw CPI body and request body
    public String responseBody;
    public String payload;
    @AuraEnabled
    public String returnType; // ET_RETURN TYPE: S / I / E
    @AuraEnabled
    public String returnMessage; // ET_RETURN MESSAGE
    @AuraEnabled
    public List<RfqStatus> rfqs;
    // Refresh (NpdRfqStatusController.syncFromSap) only: what the sync changed in Salesforce
    @AuraEnabled
    public Boolean synced;
    @AuraEnabled
    public Boolean stageChanged;
    @AuraEnabled
    public String previousStage;
    @AuraEnabled
    public String newStage;
    @AuraEnabled
    public Integer tatWritten;
    @AuraEnabled
    public Boolean syncFailed;
  }
}