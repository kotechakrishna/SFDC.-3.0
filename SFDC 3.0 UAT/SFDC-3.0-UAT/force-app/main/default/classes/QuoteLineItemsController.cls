public with sharing class QuoteLineItemsController {
    @AuraEnabled(cacheable=true)
    public static List<QuoteLineItem> getQuoteLineItemsFromStep(Id processInstanceStepId) {
        // Query the ProcessInstanceStep to get the QuoteId
        ProcessInstanceStep step = [
            SELECT ProcessInstance.TargetObjectId 
            FROM ProcessInstanceStep 
            WHERE Id = :processInstanceStepId
            LIMIT 1
        ];

        // Query the Quote Line Items using the retrieved QuoteId
        if (step != null && step.ProcessInstance.TargetObjectId != null) {
            return [
                SELECT Id, Product2.Name, Quantity, UnitPrice, TotalPrice,Base_Price_PGL__c,Base_Price_PGL_Quoted__c,Final_Price_Quoted__c,Standard_Price_1000_Pcs__c
                FROM QuoteLineItem
                WHERE QuoteId = :step.ProcessInstance.TargetObjectId
            ];
        }

        return new List<QuoteLineItem>();
    }
    
    /*@AuraEnabled(cacheable=true)
    public static Id getProcessInstanceStepIdFromApprovalRequest(Id approvalRequestId) {
        ProcessInstance approvalRequest = [
            SELECT Id
            FROM ProcessInstance
            WHERE Id = :approvalRequestId
            LIMIT 1
        ];

        if (approvalRequest == null) {
            return null;
        }

        ProcessInstanceStep step = [
            SELECT Id
            FROM ProcessInstanceStep
            WHERE ProcessInstanceId = :approvalRequest.Id
            LIMIT 1
        ];

        return step != null ? step.Id : null;
    }*/
    
    //==============
    @AuraEnabled(cacheable=true)
    public static List<QuoteLineItem> getQuoteLineItemsFromApprovalRequest(Id approvalRequestId) {
        if (approvalRequestId == null) {
            System.debug('Approval Request ID is null.');
            return new List<QuoteLineItem>();
        }

        System.debug('Approval Request ID: ' + approvalRequestId);

        // Fetch the ProcessInstanceWorkItem using the ApprovalRequest ID
        List<ProcessInstanceWorkItem> workItems = [
            SELECT Id, ProcessInstance.TargetObjectId
            FROM ProcessInstanceWorkItem
            WHERE Id = :approvalRequestId
            LIMIT 1
        ];

        if (workItems.isEmpty()) {
            System.debug('No ProcessInstanceWorkItem found for the given Approval Request ID.');
            return new List<QuoteLineItem>();
        }

        // Assuming TargetObjectId is the QuoteId
        Id quoteId = workItems[0].ProcessInstance.TargetObjectId;

        if (quoteId == null) {
            System.debug('No Quote ID found in the ProcessInstanceWorkItem.');
            return new List<QuoteLineItem>();
        }

        System.debug('Quote ID: ' + quoteId);

        // Fetch QuoteLineItems related to the QuoteId
        List<QuoteLineItem> quoteLineItems = [
            SELECT Id, Product2.Name, Product2.Id, Quantity, UnitPrice, TotalPrice, Base_Price_PGL__c, Base_Price_PGL_Quoted__c,Final_Price_Quoted__c,Standard_Price_1000_Pcs__c
            FROM QuoteLineItem
            WHERE QuoteId = :quoteId
        ];

        if (quoteLineItems.isEmpty()) {
            System.debug('No QuoteLineItems found for the Quote ID: ' + quoteId);
        } else {
            for (QuoteLineItem item : quoteLineItems) {
                System.debug('QuoteLineItem: Id=' + item.Id + ', ProductName=' + item.Product2.Name + ', Quantity=' + item.Quantity);
            }
        }

        return quoteLineItems;
    }

}