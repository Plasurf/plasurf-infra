# migrate Job 이미지. local/compose.yaml과 같은 Flyway 버전을 사용한다.
FROM flyway/flyway:12.11.0@sha256:d24a5083a9d423bbbd5b8faa49819b6211740efef9c9d4c9d5d6307788952936
COPY sql/ /flyway/sql/
CMD ["migrate"]
