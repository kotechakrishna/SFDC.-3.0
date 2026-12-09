// NpdRfqStatusController: Apex controller for the SAP RFQ status panel on New Product Development Opportunities.
// One-way (SAP -> Salesforce), only the search keys are sent to SAP.
//  - getRfqStatus: display only (page load), never updates anything
//  - syncFromSap: Refresh button; same SAP call, then the daily batch logic for this Opportunity (SAP_RFQ_Status__c,
//    stage from the NPD_Stage_Rule__mdt rules, TAT rows), reported back in Result.synced / stageChanged / tatWritten
public with sharing class NpdRfqStatusController {

    @TestVisible
    private static final String NPD_RECORD_TYPE = 'New_Product_Development';
    @TestVisible
    private static final String MSG_NO_RFQ = 'No SAP RFQ number on this Opportunity yet.';
    @TestVisible
    private static final String MSG_NOT_NPD = 'SAP RFQ status is available for New Product Development opportunities only.';
    @TestVisible
    private static final String MSG_NO_ACCESS = 'Opportunity not found or you do not have access to it.';
    @TestVisible
    private static final String MSG_SAP_UNAVAILABLE = 'SAP status is not available right now. Please try again later.';
    @TestVisible
    private static final String MSG_OTHER_OPP = 'The SAP RFQ number on this Opportunity belongs to another opportunity in SAP.';
    @TestVisible
    private static final String MSG_UNEXPECTED = 'Could not load the SAP RFQ status. Please try again or contact your administrator.';

    // Not cacheable: performs a callout to SAP. The returned rfqs list holds only the row of this Opportunity's RFQ.
    // SAP/CPI failures are reported through Result.statusCode / message (the LWC shows them); only unexpected
    // errors are thrown as AuraHandledException.
    @AuraEnabled
    public static NpdRfqStatusWrapper.Result getRfqStatus(Id opportunityId) {
        return load(opportunityId, false);
    }

    // Refresh: like getRfqStatus, then applies the SAP data to the Opportunity and its TAT rows (system mode, same as
    // the daily batch; the update stamps SAP_Status_Last_Synced__c, which exempts it from NPD_Stage_Locked_To_SAP).
    @AuraEnabled
    public static NpdRfqStatusWrapper.Result syncFromSap(Id opportunityId) {
        return load(opportunityId, true);
    }

    private static NpdRfqStatusWrapper.Result load(Id opportunityId, Boolean sync) {
        try {
            if (opportunityId == null) {
                throw newAuraException(MSG_NO_ACCESS);
            }

            List<Opportunity> opps = [
                SELECT Id, Opportunity_Id__c, SAP_RFQ_Number__c, Sales_Org__c, Division__c, StageName, RecordType.DeveloperName
                FROM Opportunity
                WHERE Id = :opportunityId
                WITH USER_MODE
                LIMIT 1
            ];
            if (opps.isEmpty()) {
                throw newAuraException(MSG_NO_ACCESS);
            }
            Opportunity opp = opps[0];

            if (opp.RecordType == null || !NPD_RECORD_TYPE.equals(opp.RecordType.DeveloperName)) {
                return info(MSG_NOT_NPD);
            }
            if (String.isBlank(opp.SAP_RFQ_Number__c)) {
                return info(MSG_NO_RFQ);
            }

            NpdRfqStatusWrapper.Result result = NpdRfqStatusService.fetchStatus(
                new List<NpdRfqStatusWrapper.FilterItem>{ NpdRfqStatusService.buildFilter(opp) });

            // Raw bodies stay server side; failure detail stays in Error_Log__c
            result.responseBody = null;
            result.payload = null;
            if (result.statusCode != 200) {
                result.message = MSG_SAP_UNAVAILABLE
                    + (result.statusCode != null && result.statusCode > 0 ? ' (HTTP ' + result.statusCode + ')' : '');
                result.rfqs = new List<NpdRfqStatusWrapper.RfqStatus>();
                return result;
            }

            NpdRfqStatusWrapper.RfqStatus row = NpdRfqStatusService.findRow(result, opp.SAP_RFQ_Number__c);
            if (row != null && !NpdRfqStatusService.belongsToOpportunity(row, opp)) {
                // The RFQ number points at another opportunity in SAP: do not show its data
                result.rfqs = new List<NpdRfqStatusWrapper.RfqStatus>();
                result.returnType = 'I';
                result.returnMessage = MSG_OTHER_OPP;
                result.message = MSG_OTHER_OPP;
                return result;
            }
            if (sync && row != null) {
                applySync(opp, result);
            }
            result.rfqs = row == null
                ? new List<NpdRfqStatusWrapper.RfqStatus>()
                : new List<NpdRfqStatusWrapper.RfqStatus>{ row };
            return result;
        } catch (AuraHandledException e) {
            throw e;
        } catch (QueryException e) {
            throw newAuraException(MSG_NO_ACCESS);
        } catch (Exception e) {
            ExceptionLogger.logException(e, opportunityId == null ? null : String.valueOf(opportunityId));
            throw newAuraException(MSG_UNEXPECTED);
        }
    }

    // TEMPORARY - CPI test only, remove before UAT: calls SAP with fixed search keys from the LWC test mode,
    // ignoring the Opportunity, and returns every row SAP sends (no ownership check).
    @AuraEnabled
    public static NpdRfqStatusWrapper.Result getRfqStatusForTest(String rfqId, String salesOrg, String division) {
        try {
            NpdRfqStatusWrapper.FilterItem item = new NpdRfqStatusWrapper.FilterItem();
            item.RFQ_ID = rfqId;
            item.SALES_ORG = String.isBlank(salesOrg) ? null : salesOrg;
            item.DIVISION = String.isBlank(division) ? null : division;
            NpdRfqStatusWrapper.Result result = NpdRfqStatusService.fetchStatus(
                new List<NpdRfqStatusWrapper.FilterItem>{ item });
            result.responseBody = null;
            result.payload = null;
            if (result.statusCode != 200) {
                result.message = MSG_SAP_UNAVAILABLE
                    + (result.statusCode != null && result.statusCode > 0 ? ' (HTTP ' + result.statusCode + ')' : '');
                result.rfqs = new List<NpdRfqStatusWrapper.RfqStatus>();
            }
            return result;
        } catch (Exception e) {
            ExceptionLogger.logException(e, rfqId);
            throw newAuraException(MSG_UNEXPECTED);
        }
    }

    // Runs the batch logic for this one Opportunity on the result already fetched and reports what changed
    private static void applySync(Opportunity opp, NpdRfqStatusWrapper.Result result) {
        NpdRfqStatusBatch batch = new NpdRfqStatusBatch();
        batch.apply(new List<Opportunity>{ opp }, result);
        String stageAfter = [SELECT StageName FROM Opportunity WHERE Id = :opp.Id WITH SYSTEM_MODE].StageName;
        result.synced = true;
        result.previousStage = opp.StageName;
        result.newStage = stageAfter;
        result.stageChanged = stageAfter != opp.StageName;
        result.tatWritten = batch.tatWritten;
        result.syncFailed = batch.updateFailures > 0 || batch.tatFailures > 0;
    }

    // Local result for cases that need no SAP call
    private static NpdRfqStatusWrapper.Result info(String text) {
        NpdRfqStatusWrapper.Result result = new NpdRfqStatusWrapper.Result();
        result.statusCode = 200;
        result.returnType = 'I';
        result.message = text;
        result.returnMessage = text;
        result.rfqs = new List<NpdRfqStatusWrapper.RfqStatus>();
        return result;
    }

    // setMessage makes the text reach the client and getMessage() in tests
    private static AuraHandledException newAuraException(String text) {
        AuraHandledException ex = new AuraHandledException(text);
        ex.setMessage(text);
        return ex;
    }
}