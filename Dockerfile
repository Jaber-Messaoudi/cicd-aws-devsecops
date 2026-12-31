# The JAR is built and tested by the pipeline before this step.
# Production: pin the base image by digest (FROM image@sha256:...).
FROM gcr.io/distroless/java21-debian13:nonroot
WORKDIR /app
COPY --chown=root:root --chmod=0444 target/app.jar /app/app.jar
USER 65532:65532
EXPOSE 8080
ENTRYPOINT ["java", "-XX:MaxRAMPercentage=75", "-jar", "/app/app.jar"]
