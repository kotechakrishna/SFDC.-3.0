import { LightningElement, api, wire } from 'lwc';
import { CloseActionScreenEvent } from 'lightning/actions';
import fetchLookupData from '@salesforce/apex/CustomLookupController.getUserRecords';
import {ShowToastEvent} from 'lightning/platformShowToastEvent';
import updateRecord from '@salesforce/apex/CustomLookupController.updateRecord';
import { getRecordNotifyChange } from 'lightning/uiRecordApi';

const DELAY = 300;

export default class ChangeOwnerTest extends LightningElement {
    @api objectApiName;
    _recordId;
    showLookup = false;
    iconName = "standard:user";
    header = 'Change Owner';
    sObjectApiName = 'User';
    // label='Contact Owner';
    placeholder = 'Search user....'
    selectedUser;
    currentRecord;
    isEmailSend;
    showSpinner = false;
    isEmailSend = false;

    recordToUpdate = {};

    lstResult = [];
    searchKey = "";
    delayTimeout;
    selectedRecord = {};
    defaultUser = {}
    selectedUser;


    @api set recordId(value){
        this._recordId = value;
        if(this._recordId){
            this.fetchLookupData();
        }
    }

    get recordId(){
        return this._recordId;
    }

   async fetchLookupData(){
        try{
            this.showSpinner = true;
            let result = await fetchLookupData({ searchKey: this.searchKey, recordId: this._recordId});
            if(result.isSuccessed){
                this.lstResult = result.listOfUser;                
                this.header = 'Change ' + this.objectApiName + ' Owner';
                this.currentRecord = result.currentRecord;
                this.showLookup = true;
                this.delayTimeout = setTimeout(() => {
                    this.toggleResult(null, 'connectedcallback');
                }, DELAY);
            }else{
                this.showToastMessage("error", "Error!", result.message, []);
                this.showSpinner = false;
            }                
        }catch(error){
            console.log('error', JSON.stringify(error));
            this.showToastMessage("error", "Error!", error.body.message, []);
        }finally{           
            this.showSpinner = false;            
        }
    }
    /**
      @description : PREVENT THE DEFAULT ACTION ON ENTER BUTTON
      @author      :  | 
      @params      : EVENT
      @return      : void
     **/
    handleKeyPress(event) {
        if (event.keyCode === 13) {
            event.preventDefault();
        }
    }
    
     /**
     @description : ON CHANGE OF INPUT, ASSIGN SEARCH KEY TO GLOBAL VARIABLE
     @author      : Deepak A | 01-08-2024
     @params      : EVENT
     @return      : void
     **/     
    handleKeyChange(event) {
        this.isSearchLoading = true;
        this.selectedUser = undefined;
        window.clearTimeout(this.delayTimeout);
        const searchKey = event.target.value;
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        this.delayTimeout = setTimeout(() => {
            this.searchKey = searchKey;
            this.fetchLookupData();
        }, DELAY);
    }
     /**
     @description : METHOD TO TOGGLE LOOKUP RESULT SECTION ON UI
     @author      : Deepak A |  
     @params      : EVENT
     @return      : void
     **/     
    toggleResult(event, whichEvent) {
        const lookupInputContainer = this.template.querySelector(".lookupInputContainer");
        const clsList = lookupInputContainer.classList;
        var whichEvent = whichEvent === 'connectedcallback' ? whichEvent :event.target.getAttribute("data-source");
        switch (whichEvent) {            
            case "searchInputField":
                clsList.add("slds-is-open");
                break;
            case "lookupContainer":
                clsList.remove("slds-is-open");
                break;
            case "connectedcallback":
                clsList.add("slds-is-open");
                break;
            case null:
                clsList.remove("slds-is-open");
                 break;
            default:
               //clsList.remove("slds-is-open");
                // HANDLE UNEXPECTED CASES
                break;
        }
    }

    
     /**
     @description : METHOD TO CLEAR SELECTED LOOKUP RECORD
     @author      : Deepak A | 01-08-2024
     @params      : EVENT
     @return      : void
    **/     
    handleRemove(event) {
        this.selectedUser = undefined;
        console.log("handleRemove ###", this.selectedUser);
        event.preventDefault();
        this.searchKey = "";
        this.selectedRecord = {};
        //this.lookupUpdatehandler(undefined);
        this.removePill();
    }

    
     /**
     @description : REMOVE SELECTED PILL AND DISPLAY INPUT FIELD AGAIN
     @author      : Deepak A | 01-08-2024
     @params      : NA
     @return      : void
    **/     
    removePill() {
        const searchBoxWrapper = this.template.querySelector(".searchBoxWrapper");
        searchBoxWrapper.classList.remove("slds-hide");
        searchBoxWrapper.classList.add("slds-show");

        const pillDiv = this.template.querySelector(".pillDiv");
        pillDiv.classList.remove("slds-show");
        pillDiv.classList.add("slds-hide");
    }

    
     /**
     @description : METHOD TO UPDATE SELECTED RECORD FROM SEARCH RESULT
     @author      : Deepak A | 01-08-2024
     @params      : EVENT
     @return      : void
     **/
     
    handelSelectedRecord(event) {
        console.log('handelSelectedRecord');
        var objId = event.target.getAttribute("data-recid");
        this.selectedRecord = this.lstResult.find((data) => data.Id === objId);
        console.log('selectedRecord##',this.selectedRecord);
        this.selectedUser = this.selectedRecord.Id;
        console.log('this.selectedUser##',this.selectedUser);
        //this.lookupUpdatehandler(this.selectedRecord);
        this.handelSelectRecordHelper();
    }

    
    /**
    @description : METHOD TO HANDLE SELECTED RECORD
    @author      : Deepak A| 01-08-2024
    @params      : NA
    @return      : void
    **/
    
    handelSelectRecordHelper() {
        this.template.querySelector(".lookupInputContainer").classList.remove("slds-is-open");

        const searchBoxWrapper = this.template.querySelector(".searchBoxWrapper");
        searchBoxWrapper.classList.remove("slds-show");
        searchBoxWrapper.classList.add("slds-hide");

        const pillDiv = this.template.querySelector(".pillDiv");
        pillDiv.classList.remove("slds-hide");
        pillDiv.classList.add("slds-show");
    }

    handlechange(event){
        this.isEmailSend = event.target.checked;
    }

    /**
      @description : HANDLE SAVE .
      @author      :  | 
      @params      : event
      @return      : void
     **/ 
    async handleSave(){
        if(this.selectedUser === undefined){
            this.showToastMessage("error", "Error!", 'Please select the different owner since the selected user is not in the hierarchy!!!!', []);
        }
        if(this.selectedUser !== undefined && this.selectedUser === this.currentRecord.Owner.Id){
            this.showToastMessage("error", "Error!", this.currentRecord.Owner.Name +' already owns this record.', []);
        }

        if(this.selectedUser !== undefined && this.selectedUser !== this.currentRecord.Owner.Id){
            this.recordToUpdate = {
                isEmailSend: this.isEmailSend,
                id: this.currentRecord.Id,
                ownerId: this.selectedUser
            }

            try{
                this.showSpinner = true;
                let result = await updateRecord({
                    recordToUpdate: this.recordToUpdate
                });
                if(result.isSuccessed){
                    this.showToastMessage("success", "Success!", 'Record saved successfully', []);
                    this.handleCancel();
                    getRecordNotifyChange([{recordId: this._recordId}]);
                }else{
                    this.showToastMessage("error", "Error!", result.message, []);
                }                
            }catch(error){
                console.log('error', JSON.stringify(error));
                this.showToastMessage("error", "Error!", error.body.message, []);
            }finally{
                this.handleCancel()
                this.showSpinner = false;
            }
        }
    }

    /**
      @description : HANDLE THE LOOKUP-UPDATE FIELD.
      @author      :  | 
      @params      : event
      @return      : void
     **/ 
      handleCancel() {
        this.dispatchEvent(new CloseActionScreenEvent());
    }
    
    /**
     @description : DISPLAYS TOAST MESSAGE.
     @author      : Deepak A | 01-08-2024
     @params      : VARIANT - SUCCESS/ERROR/WARNING/INFO, TITLE - TOAST TITLE, MESSAGE - TOAST MESSAGE, MESSAGEDATA - URL LINKS
     @return      : void     
    **/     
    showToastMessage(variant, title, message, messageData) {
        // STOPS THE SPINNER BEFORE DISPLAYING TOAST MESSAGE
        this.showSpinner = false;

        if (!variant || !message || !title) {
            return;
        }

        const toastEvt = new ShowToastEvent({
            variant: variant,
            title: title,
            message: message,
            messageData: messageData
        });
        this.dispatchEvent(toastEvt);
    }

}