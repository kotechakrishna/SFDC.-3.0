import { LightningElement, track, wire } from 'lwc';  
import getAllUsers from '@salesforce/apex/AccountOwnershipController.getAllUsers';  
import getAccountsByOwnerId from '@salesforce/apex/AccountOwnershipController.getAccountsByOwnerId';  
import updateAccountOwners from '@salesforce/apex/AccountOwnershipController.updateAccountOwners';  
import checkUserPermission from '@salesforce/apex/AccountOwnershipController.checkUserPermission';  
import { ShowToastEvent } from 'lightning/platformShowToastEvent';  
import USER_ID from '@salesforce/user/Id';  


export default class AccountOwnerManager extends LightningElement {  
    @track users = [];  
    @track accounts = [];  
    @track selectedUserId;  
    @track selectedAccountIds = [];  
    @track newOwnerId;  
    @track isStep1 = true;  
    @track isStep2 = false;  
    @track isStep3 = false;  
    @track selectAll = false;  
    @track hasBulkReassignmentPermission = false;  
  
    connectedCallback() {  
        checkUserPermission()  
            .then(hasPermission => {  
                this.hasBulkReassignmentPermission = hasPermission;  
                if (!this.hasBulkReassignmentPermission) {  
                    this.selectedUserId = USER_ID;  
                    this.fetchAccounts();  
                    this.isStep1 = false;  
                    this.isStep2 = true;  
                }  
            })  
            .catch(error => {  
                console.error('Error checking user permission:', error);  
                this.showToast('Error', 'Failed to check user permissions', 'error');  
            });  
    }  
  
    @wire(getAllUsers)  
    wiredUsers({ error, data }) {  
        if (data) {  
            this.users = data.map(user => ({ label: user.Name, value: user.Id }));  
        } else if (error) {  
            console.error('Error fetching users:', error);  
            this.showToast('Error', 'Failed to fetch users', 'error');  
        }  
    }  
  
    handleUserChange(event) {  
        this.selectedUserId = event.detail.value;  
    }  
  
    handleAccountSelection(event) {  
        this.selectedAccountIds = event.detail.value;  
        this.selectAll = this.selectedAccountIds.length === this.accounts.length;  
    }  
  
    handleSelectAllChange(event) {  
        this.selectAll = event.target.checked;  
        if (this.selectAll) {  
            this.selectedAccountIds = this.accounts.map(account => account.value);  
        } else {  
            this.selectedAccountIds = [];  
        }  
    }  
  
    handleNewOwnerChange(event) {  
        this.newOwnerId = event.detail.value;  
    }  
  
    handleNext() {  
        if (this.isStep1 && this.selectedUserId) {  
            this.fetchAccounts();  
            this.isStep1 = false;  
            this.isStep2 = true;  
        } else if (this.isStep2 && this.selectedAccountIds.length > 0) {  
            this.isStep2 = false;  
            this.isStep3 = true;  
        }  
    }  
  
    handleBack() {  
        if (this.isStep2) {  
            this.isStep2 = false;  
            this.isStep1 = true;  
        } else if (this.isStep3) {  
            this.isStep3 = false;  
            this.isStep2 = true;  
        }  
    }  
  
    handleDone() {  
        if (this.isStep3 && this.newOwnerId) {  
            updateAccountOwners({ accountIds: this.selectedAccountIds, newOwnerId: this.newOwnerId })  
                .then(() => {  
                    this.showToast('Success', 'Account owners updated successfully', 'success');  
                    this.resetComponent();  
                })  
                .catch(error => {  
                    console.error('Error updating account owners:', error);  
                    this.showToast('Error', 'Failed to update account owners', 'error');  
                });  
        }  
    }  
  
    fetchAccounts() {    
        getAccountsByOwnerId({ ownerId: this.selectedUserId })    
            .then(data => {    
                // Use the custom field 'Account_Name_with_Record_type__c' for the label  
                this.accounts = data.map(account => ({ label: account.Account_Name_with_Record_type__c, value: account.Id }));    
            })    
            .catch(error => {    
                console.error('Error fetching accounts:', error);    
                this.showToast('Error', 'Failed to fetch accounts', 'error');    
            });    
    }  
    
  
    resetComponent() {  
        this.isStep1 = true;  
        this.isStep2 = false;  
        this.isStep3 = false;  
        this.selectedUserId = null;  
        this.selectedAccountIds = [];  
        this.newOwnerId = null;  
        this.accounts = [];  
        this.selectAll = false;  
    }  
  
    showToast(title, message, variant) {  
        const event = new ShowToastEvent({  
            title,  
            message,  
            variant,  
        });  
        this.dispatchEvent(event);  
    }  
}