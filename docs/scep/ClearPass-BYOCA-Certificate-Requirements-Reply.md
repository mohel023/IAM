# ClearPass – Certificate requirements reply

Hi Team,

Thank you for sharing the certificate requirements.

As part of the migration to the target environment, a new single-tier AD CS infrastructure will be deployed together with Microsoft Cloud PKI using the BYOCA deployment model.

## 1. ClearPass Server Certificates

The RADIUS/EAP server certificates for both ClearPass appliances will be issued by the new AD CS Certification Authority.

A dedicated certificate template will be configured with the following proposed parameters:

- Extended Key Usage: Server Authentication.
- Key algorithm: RSA, minimum 2048 bits.
- Signature algorithm: SHA-256 or higher.
- Subject Name: ClearPass server FQDN.
- SAN: corresponding DNS FQDN and any required service aliases.
- Enrollment method: manual CSR submission.

The CSRs should be generated directly from each ClearPass appliance to ensure that the private keys remain on the respective appliances.

Once AD CS and the certificate template are available, the CSRs can be submitted to us for validation and signing.

Could you please confirm the final FQDNs of both appliances and whether any additional DNS aliases are required?

## 2. Importing CA Certificates into ClearPass

Corporate endpoint certificates for 802.1X authentication will be issued through Microsoft Cloud PKI BYOCA, signed by the new target AD CS Certification Authority.

The following public CA certificates will be provided once the infrastructure is operational:

- Target AD CS Root CA certificate.
- Microsoft Cloud PKI BYOCA Issuing CA certificate.

The corresponding CRL and AIA URLs will also be communicated to ensure proper certificate chain validation and revocation checking.

## 3. CA Certificates for Active Directory Integration

The target Domain Controllers will use certificates issued by the new AD CS infrastructure to support LDAPS communication over TCP 636.

The appropriate certificate template and auto-enrollment mechanism will be configured, and LDAPS connectivity will be validated before confirming operational readiness.

## Additional clarification

To finalize the configuration, could you please confirm:

- The ClearPass software version.
- Whether machine authentication, user authentication or both are required.
- The supported certificate revocation checking mechanisms, particularly CRL.
- Whether ClearPass will rely on Active Directory computer objects or Intune integration to authorize Entra ID-joined devices.

The final certificate parameters will be confirmed following the cybersecurity team's validation.

Best regards
